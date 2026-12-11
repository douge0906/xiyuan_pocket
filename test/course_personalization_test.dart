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

Future<void> _openSettings(WidgetTester tester) async {
  await StorageService.saveGuideSeen('course_export');
  tester.view.physicalSize = const Size(430, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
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
    await tester.pumpWidget(MaterialApp(home: Builder(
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
    await tester.tap(find.text('方案三'));
    await tester.pumpAndSettle();
    expect(find.text('紧凑青绿'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(applied, isNull);

    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('清透蓝'), findsOneWidget);
    await tester.tap(find.text('方案三'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用此方案'));
    await tester.pumpAndSettle();
    expect(applied, CourseColorScheme.vivid);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CourseStorage.applyDisplayToCache(CourseStorage.defaultDisplaySettings());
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
    await tester.tap(find.text('课程卡'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('方案一').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('方案三').last);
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
    await tester.tap(find.text('数据与同步'));
    await tester.pumpAndSettle();
    final reset = find.text('恢复默认设置');
    await tester.ensureVisible(reset);
    await tester.tap(reset);
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('布局与网格'));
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
