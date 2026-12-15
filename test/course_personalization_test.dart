import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/models/course_model.dart';
import 'package:xiyuan_pocket/pages/tools/course_table_settings_page.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/services/course_transfer_service.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/services/timetable/timetable_import_service.dart';
import 'package:xiyuan_pocket/services/timetable/timetable_models.dart';
import 'package:xiyuan_pocket/widgets/course_grid_widgets.dart';
import 'package:xiyuan_pocket/widgets/course_day_header.dart';
import 'package:xiyuan_pocket/widgets/course_style_preview.dart';
import 'package:xiyuan_pocket/widgets/course_scheme_picker.dart';

const _settingsKey = 'course_display_settings_v1';

class _JsonPicker extends FilePicker {
  _JsonPicker(this.data);
  final Map<String, dynamic> data;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(data)));
    return FilePickerResult([
      PlatformFile(name: 'backup.json', size: bytes.length, bytes: bytes),
    ]);
  }
}

Course _course({
  String name = '概率统计',
  String classroom = '',
  int weekday = 1,
  int slot = 1,
}) =>
    Course(
      id: 'course-$weekday-$slot',
      name: name,
      classroom: classroom,
      weekday: weekday,
      startSlot: slot,
      endSlot: slot,
      weeks: '1-20周',
      colorValue: 0xFFD2E5F8,
    );

TimetableCourseItem _item(Course course) => TimetableCourseItem(
      name: course.name,
      classroom: course.classroom,
      teacher: course.teacher,
      weekday: course.weekday,
      startSlot: course.startSlot,
      endSlot: course.endSlot,
      weeks: course.weeks,
    );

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
    theme: dark ? ThemeData.dark() : ThemeData.light(),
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

void main() {
  testWidgets('三套课表方案即时切换，返回时不应用预览', (tester) async {
    CourseColorScheme? applied;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () async => applied = await CourseSchemePicker.show(
            context,
            initial: CourseColorScheme.soft,
          ),
          child: const Text('打开课表方案'),
        ),
      ),
    )));
    final open = find.text('打开课表方案');
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('清透蓝'), findsOneWidget);
    await tester.tap(find.text('方案二'));
    await tester.pumpAndSettle();
    expect(find.text('暖白纸面'), findsOneWidget);
    await tester.tap(find.text('wakeup'));
    await tester.pumpAndSettle();
    expect(find.text('wakeup'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(applied, isNull);

    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('清透蓝'), findsOneWidget);
    await tester.tap(find.text('wakeup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用此方案'));
    await tester.pumpAndSettle();
    expect(applied, CourseColorScheme.vivid);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    // 每个导入测试都从独立的选择器开始，不能假定上一条用例已初始化插件。
    FilePicker.platform = _JsonPicker({});
    SharedPreferences.setMockInitialValues({});
    CourseStorage.applyDisplayToCache(CourseStorage.defaultDisplaySettings());
  });

  test('日常使用晴空渐变，只升级旧的默认背景，暖白和 wakeup 独立', () async {
    final daily = await CourseStorage.loadDisplaySettings();
    expect(daily['backgroundColor'], 0xffe3f6ff);
    expect(daily['gradientEnd'], 0xffadc9f8);
    expect(
        CourseStorage.builtInAppearance(
            CourseColorScheme.standard)['gradientEnd'],
        isNull);
    expect(
        CourseStorage.builtInAppearance(CourseColorScheme.vivid)['gradientEnd'],
        0xffbecee5);
    final old = {
      ...daily,
      'backgroundColor': 0xffc6ddf7,
      'gradientEnd': null,
      'bgGradientStrength': .78
    }..remove('_skyBlueV1');
    await CourseStorage.saveDisplaySettings(old);
    expect(
        CourseSchemeChoices.matching(await CourseStorage.loadDisplaySettings()),
        CourseColorScheme.soft);
    for (final custom in [
      {'bgGradient': false},
      {'bgGradientStrength': .5},
      {'backgroundImage': 'photo.jpg'},
      {'scheme': 'vivid'},
      {'gradientEnd': 0xff123456}
    ]) {
      await CourseStorage.saveDisplaySettings({...old, ...custom});
      final result = await CourseStorage.loadDisplaySettings();
      expect(result['backgroundColor'], 0xffc6ddf7);
      expect(result['gradientEnd'], custom['gradientEnd']);
    }
    expect(
        CourseStorage.applyAppearance(
            daily, {'backgroundColor': 0xffccffcc})['gradientEnd'],
        isNull);
  });

  test('日常方案手调后可完整复现 wakeup，旧方案三不受影响', () async {
    final initial = await CourseStorage.loadDisplaySettings();
    final old = {...initial, 'scheme': 'vivid', 'rowHeight': 38.0}
      ..remove('gradientEnd')
      ..remove('compactHeader')
      ..remove('todayLast')
      ..remove('chalkCards')
      ..remove('weekLabels');
    await CourseStorage.saveDisplaySettings(old);
    CourseStorage.applyDisplayToCache(
        await CourseStorage.loadDisplaySettings());
    expect(CourseStorage.chalkCardsCache, isFalse);
    expect(CourseStorage.rowHeightCache, 38);
    expect(CourseStorage.gradientEndCache, isNull);

    final manual = {
      ...initial,
      ...CourseStorage.defaultAppearance(),
      'compactHeader': true,
      'todayLast': true,
      'chalkCards': true,
      'weekLabels': true,
      'showOtherWeeks': true,
      'otherWeeksDim': .5 + 3 * .05,
      'rowHeight': 72.0,
      'timeColWidth': 32.0,
      'dateRowHeight': 44.0,
      'blockPad': 3.0,
      'blockRadius': 5.0,
      'blockBorderWidth': 12 * .1,
      'showTeacherOnCard': false,
      'scheme': 'vivid',
      'backgroundColor': 0xffe8e8f4,
      'gradientEnd': 0xffbecee5,
      'bgGradientStrength': 1.0,
      'bgGradientStyle': 'vertical',
    };
    await CourseStorage.saveDisplaySettings(manual);
    final saved = await CourseStorage.loadDisplaySettings();
    expect(CourseSchemeChoices.matching(saved), CourseColorScheme.vivid);
    expect(
        CourseSchemeChoices.matching({...saved, 'todayLast': false}), isNull);
    CourseStorage.applyDisplayToCache(saved);
    expect(CourseStorage.gradientEndCache, 0xffbecee5);
    expect(CourseStorage.compactHeaderCache, isTrue);
    expect(CourseStorage.todayLastCache, isTrue);
    expect(CourseStorage.weekLabelsCache, isTrue);
    for (var today = 1; today <= 7; today++) {
      final last = CourseStorage.weekPageCount(today);
      for (var d = 1; d <= 7; d++) {
        final col = CourseStorage.columnOf(d, today);
        expect(CourseStorage.weekdayAt(col, today), d);
        expect(
            CourseStorage.weekOfColumn(
                d > today ? last : CourseStorage.weekCountCache, d, today),
            CourseStorage.weekCountCache);
      }
    }
  });

  testWidgets('周二结尾的七列按实际日期排课、标出单双周并保留点击坐标', (tester) async {
    CourseStorage.applyDisplayToCache(
        CourseStorage.builtInAppearance(CourseColorScheme.vivid));
    final start = DateTime(2026, 8, 31);
    expect(CourseStorage.firstVisibleDay(start, 2, 2), DateTime(2026, 9, 2));
    Course lesson(String name, int day, CourseWeekType type) => Course(
        id: name,
        name: name,
        weekday: day,
        startSlot: 1,
        endSlot: 2,
        weeks: '1-16周',
        weekType: type,
        classroom: '科教楼410',
        colorValue: 0xffd2e5f8);
    int? tapped;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 390,
                child: Column(children: [
                  CourseDayHeader(
                      selectedWeek: 2,
                      todayWeekday: 2,
                      semesterStart: start,
                      onSemesterStartChanged: (_) {},
                      onWeekChanged: (_) {},
                      isDark: false),
                  SizedBox(
                      height: 144,
                      child: CourseWeekGrid(
                        blocks: kDefaultCourseBlocks.take(2).toList(),
                        selectedWeek: 2,
                        todayWeekday: 2,
                        courses: [
                          lesson('城市导论', 3, CourseWeekType.odd),
                          lesson('非本周课', 4, CourseWeekType.even),
                          lesson('匹克球', 2, CourseWeekType.even)
                        ],
                        isDark: false,
                        surfaceColor: Colors.white,
                        onOpenAdd: (day, _, __) => tapped = day,
                        onOpenDetail: (_) {},
                        onResolveConflict: (_) {},
                      )),
                ])))));
    for (final tag in ['单周', '双周', '非本周']) {
      expect(find.text(tag), findsOneWidget);
    }
    for (final pair in [('城市导论', '三'), ('非本周课', '四'), ('匹克球', '二')]) {
      final card = find.ancestor(
          of: find.text(pair.$1), matching: find.byType(CourseCardWidget));
      final day = find.descendant(
          of: find.byType(CourseDayHeader), matching: find.text(pair.$2));
      expect(tester.getCenter(card).dx, closeTo(tester.getCenter(day).dx, 1));
    }
    final empty = find.byType(CourseDayCell).at(2);
    await tester.tap(empty);
    expect(tapped, DateTime.friday);
    expect(tester.takeException(), isNull);
  });

  testWidgets('双色背景可分别编辑、互换和切回纯色，写回设置', (tester) async {
    await _openSettings(tester);
    Future<void> press(Finder target) async {
      await Scrollable.ensureVisible(tester.element(target.first),
          alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(target.first);
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('配色'));
    await tester.pumpAndSettle();
    await press(find.text('课表背景色'));
    await press(find.text('雾蓝'));
    expect(CourseStorage.backgroundColorCache, 0xffe8e8f4);
    expect(CourseStorage.gradientEndCache, 0xffbecee5);
    await press(find.text('结束色'));
    await press(find.byKey(const ValueKey('course-color-code')));
    await tester.enterText(find.byType(TextField).last, '#abc');
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(find.text('请输入六位颜色代码'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '#ACCDEF');
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(
        (await CourseStorage.loadDisplaySettings())['gradientEnd'], 0xffaccdef);
    await press(find.byTooltip('交换两色'));
    expect(CourseStorage.backgroundColorCache, 0xffaccdef);
    expect(CourseStorage.gradientEndCache, 0xffe8e8f4);
    await press(find.text('纯色'));
    final saved = await CourseStorage.loadDisplaySettings();
    expect(saved['gradientEnd'], isNull);
    expect(saved['bgGradient'], isFalse);
  });

  testWidgets('窄屏深色大字可比较方案并保留周视图，取消后恢复', (tester) async {
    final initial = await CourseStorage.loadDisplaySettings();
    await _openSettings(tester,
        size: const Size(320, 640), dark: true, scale: 1.4);

    await tester.tap(find.text('方案'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('易读'));
    await tester.pumpAndSettle();
    expect(CourseStorage.schemeCache, CourseColorScheme.standard);
    final selectedLabel = tester.widget<Text>(find.text('易读'));
    expect(selectedLabel.style!.color!.computeLuminance(), greaterThan(0.5));
    expect((await CourseStorage.loadDisplaySettings())['scheme'],
        initial['scheme']);

    await tester.tap(find.text('wakeup'));
    await tester.pumpAndSettle();
    expect(find.text('单张卡片'), findsNothing);
    expect(find.byType(CourseWeekGrid), findsOneWidget);
    expect(tester.getSize(find.byType(ListView)).height, greaterThan(300));
    await tester.tap(find.text('取消预览'));
    await tester.pumpAndSettle();
    expect(CourseStorage.schemeCache, CourseColorScheme.soft);
    expect(find.text('应用到全局'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('应用范围可独立保存，其他课表继续使用原全局设置', (tester) async {
    final current =
        await CourseStorage.createTable(name: '本学期课表', courses: [_course()]);
    final other = await CourseStorage.createTable(name: '另一个课表');
    await CourseStorage.switchTable(current);
    await _openSettings(tester);
    await tester.tap(find.text('方案'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('wakeup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('布局'));
    await tester.pumpAndSettle();
    final option = find
        .ancestor(of: find.text('显示非本周课程'), matching: find.byType(Row))
        .first;
    final toggle = find.descendant(of: option, matching: find.byType(Switch));
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    expect(CourseStorage.showOtherWeeksCache, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(CourseStorage.showOtherWeeksCache, isFalse);
    expect((await CourseStorage.loadDisplayForTable(current))['showOtherWeeks'],
        isFalse);
    await tester.tap(find.text('方案'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('仅用于这份课表'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用到本表'));
    await tester.pumpAndSettle();

    expect(
        (await CourseStorage.loadDisplayForTable(current))['scheme'], 'vivid');
    expect((await CourseStorage.loadDisplayForTable(other))['scheme'], 'soft');
    expect((await CourseStorage.loadDisplayForTable(current))['showOtherWeeks'],
        isFalse);
    final table = await CourseStorage.loadDisplayForTable(current);
    expect(table['gradientEnd'], 0xffbecee5);
    expect(table['chalkCards'], isTrue);
    expect((await CourseStorage.loadDisplayForTable(other))['gradientEnd'],
        CourseStorage.skyBottom);
    expect((await CourseStorage.loadTableAppearance(current)).name, isNull);

    await tester.tap(find.text('易读'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<CheckboxListTile>(
                find.widgetWithText(CheckboxListTile, '仅用于这份课表'))
            .value,
        isTrue);
    await tester.tap(find.text('仅用于这份课表'));
    await tester.pumpAndSettle();
    expect(find.text('本表改为跟随全局外观'), findsOneWidget);
    await tester.tap(find.text('应用到全局'));
    await tester.pumpAndSettle();

    expect((await CourseStorage.loadDisplayForTable(current))['scheme'],
        'standard');
    expect(
        (await CourseStorage.loadDisplayForTable(other))['scheme'], 'standard');
    expect(
        (await CourseStorage.loadTableAppearance(current)).overrides, isEmpty);
  });

  test('日期栏高度按保存值渲染，且恢复外观使用首次安装的默认值', () async {
    final initial = await CourseStorage.loadDisplaySettings();
    expect(CourseStorage.defaultAppearance()['dateRowHeight'],
        initial['dateRowHeight']);
    await CourseStorage.saveDisplaySettings({...initial, 'dateRowHeight': 56});
    CourseStorage.applyDisplayToCache(
        await CourseStorage.loadDisplaySettings());
    expect(CourseStorage.dateRowHeightCache, 56);
  });

  testWidgets('更换配色和重选配色都保留手调行高与背景', (tester) async {
    await CourseStorage.saveDisplaySettings({
      ...await CourseStorage.loadDisplaySettings(),
      'rowHeight': 100,
      'backgroundColor': 0xFF123456,
      'showGridLines': true,
    });
    await _openSettings(tester);
    await tester.tap(find.text('配色'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('方案一').last);
    await tester.tap(find.text('方案一').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('wakeup').last);
    await tester.pumpAndSettle();
    final saved = await CourseStorage.loadDisplaySettings();
    expect(saved['scheme'], 'vivid');
    expect(saved['rowHeight'], 100);
    expect(saved['backgroundColor'], 0xFF123456);
    expect(saved['showGridLines'], isTrue);
  });

  testWidgets('恢复外观后立即调整开关，旧设置不会复活', (tester) async {
    final initial = await CourseStorage.loadDisplaySettings();
    await CourseStorage.saveDisplaySettings({
      ...initial,
      'hideDateRow': true,
      'showGridLines': true,
      'weekCount': 22,
      'autoUpdateOnLaunch': true,
    });
    await _openSettings(tester);
    await tester.tap(find.text('方案'));
    await tester.pumpAndSettle();
    final reset = find.text('恢复默认外观');
    await tester.ensureVisible(reset);
    await tester.tap(reset);
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('布局'));
    await tester.pumpAndSettle();
    final toggle = find.byType(Switch).at(1);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    final saved =
        jsonDecode(prefs.getString(_settingsKey)!) as Map<String, dynamic>;
    expect(saved['hideDateRow'], isFalse);
    expect(saved['showOtherWeeks'], isTrue);
    expect(saved['weekCount'], 22);
    expect(saved['autoUpdateOnLaunch'], isTrue);
  });

  testWidgets('预览自动定位下午课，空白周仍显示内置示例', (tester) async {
    Widget preview(int week, List<Course> courses) => MaterialApp(
          home: Scaffold(
            body: CourseStylePreview(
              courses: courses,
              week: week,
              monday: DateTime(2026, 9, 7).add(Duration(days: (week - 1) * 7)),
              todayWeekday: 1,
            ),
          ),
        );
    await tester.pumpWidget(preview(1, [_course(slot: 7)]));
    expect(find.text('概率统计'), findsOneWidget);
    await tester.pumpWidget(preview(19, []));
    expect(find.byType(CourseCardWidget), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('课程卡遵守隐藏字段，并按用户指定优先级保留一行', (tester) async {
    Future<void> show(Course course) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                  width: 132,
                  height: 28,
                  child: CourseCardWidget(course: course)),
            ),
          ),
        ));
    CourseStorage.showNameOnCardCache = false;
    await show(_course());
    expect(find.text('概率统计'), findsNothing);
    CourseStorage.showNameOnCardCache = true;
    CourseStorage.classroomFirstOnCardCache = true;
    await show(_course(classroom: '思源楼 201'));
    expect(find.text('@思源楼 201'), findsOneWidget);
    expect(find.text('概率统计'), findsNothing);
    CourseStorage.classroomFirstOnCardCache = false;
    await show(_course(classroom: '思源楼 201'));
    expect(find.text('@思源楼 201'), findsNothing);
    expect(find.text('概率统计'), findsOneWidget);
  });

  test('单份课表独立解析方案和微调，重命名后仍可跟随', () async {
    final global = await CourseStorage.loadDisplaySettings();
    await CourseStorage.saveDisplaySettings({...global, 'rowHeight': 52});
    await CourseStorage.saveAppearancePresets({
      '实验周': {'rowHeight': 84, 'dateRowHeight': 56},
    });
    await CourseStorage.saveTableAppearance('labs', '实验周',
        overrides: {'rowHeight': 75});
    expect(
        (await CourseStorage.loadDisplayForTable('labs'))['dateRowHeight'], 56);
    expect((await CourseStorage.loadDisplayForTable('labs'))['rowHeight'], 75);
    expect(
        (await CourseStorage.loadDisplayForTable('regular'))['rowHeight'], 52);
    await CourseStorage.saveAppearancePresets({
      '实验课': {'rowHeight': 84, 'dateRowHeight': 64},
    });
    await CourseStorage.renameAppearanceBinding('实验周', '实验课');
    expect(
        (await CourseStorage.loadDisplayForTable('labs'))['dateRowHeight'], 64);
    await CourseStorage.saveTableAppearance('labs', null);
    expect((await CourseStorage.loadDisplayForTable('labs'))['rowHeight'], 52);
  });

  test('部分外观保留照片，导出的外观字段排除本机路径', () {
    final display = {'backgroundImage': 'owned.png', 'backgroundColor': null};
    final next = CourseStorage.applyAppearance(display, {'rowHeight': 80});
    expect(next['backgroundImage'], 'owned.png');
    expect(
        CourseStorage.appearanceOfDisplay(next).containsKey('backgroundImage'),
        isFalse);
    final withNewColor =
        CourseStorage.applyAppearance(next, {'backgroundColor': 0xFFC6DDF7});
    expect(withNewColor['backgroundImage'], '');
  });

  test('导入完整方案校验失败时保留原外观', () async {
    FilePicker.platform = _JsonPicker({
      'schema': CourseTransferService.bundleSchema,
      'version': CourseTransferService.formatVersion,
      'appearance': {'rowHeight': 118},
      'tables': List.filled(21, {}),
    });
    final initial = (await CourseStorage.loadDisplaySettings())['rowHeight'];
    await expectLater(
      CourseTransferService.importBundle(),
      throwsA(isA<CourseTransferException>()),
    );
    expect((await CourseStorage.loadDisplaySettings())['rowHeight'], initial);
  });

  test('导入完整方案保留仅用于指定课表的外观', () async {
    final originalPicker = FilePicker.platform;
    addTearDown(() => FilePicker.platform = originalPicker);
    FilePicker.platform = _JsonPicker({
      'schema': CourseTransferService.bundleSchema,
      'version': CourseTransferService.formatVersion,
      'activeId': 'sample',
      'tables': [
        {
          'id': 'sample',
          'name': '导入课表',
          'courses': [_course().toJson()],
        },
      ],
      'tableAppearances': {
        'sample': {
          'name': null,
          'overrides': {'scheme': 'vivid', 'rowHeight': 38}
        },
      },
    });
    final result = await CourseTransferService.importBundle();
    final id = await CourseStorage.activeTableId();
    expect(result.tables, 1);
    expect((await CourseStorage.loadDisplayForTable(id))['rowHeight'], 38);
    expect((await CourseStorage.loadDisplaySettings())['scheme'], 'soft');
  });

  test('同名但不同时间的课节仅换序时没有变更', () {
    final monday = _course();
    final thursday = _course(weekday: 4, slot: 7);
    final diff = TimetableImportService.diff(
        [monday, thursday], [_item(thursday), _item(monday)]);
    expect(diff.changed, 0);
    expect(diff.added, 0);
    expect(diff.removed, 0);
  });
}
