import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/course_table.dart';
import 'course_reminder_service.dart';
import 'course_storage.dart';
import 'widget_sync_service.dart';

/// 课表方案导出 / 导入。
///
/// 文件格式刻意做成独立于本地存储的稳定结构：
/// ```json
/// {
///   "schema": "xiyuan.course.tables",
///   "version": 1,
///   "exportedAt": "2026-10-28T20:00:00",
///   "activeId": "t_xxx",
///   "tables": [CourseTable.toJson(), ...]
/// }
/// ```
/// 导入走 [CourseStorage.createTable]，因此会自动复用空占位课表、
/// 生成新 id，不覆盖本机已有课表。
class CourseTransferService {
  CourseTransferService._();

  static const String schema = 'xiyuan.course.tables';
  static const int formatVersion = 1;

  /// 「完整方案」的 schema（2026-11-04，用户 m20128 #2）。
  ///
  /// 用户原话：「我的外观方案导出导入和课表方案有点重复。仅保留一个可以
  /// 全量控制各项参数的方案。」——此前是两份文件、两个入口，各带走一半，
  /// 用户换手机要导两次、还容易只导一半。现在合成一份：
  /// 课表（含每张表的学期开学日）+ 当前显示/外观设置 + 已存外观方案。
  /// 读的时候两个 schema 都认，老文件照样能导入。
  static const String bundleSchema = 'xiyuan.full.bundle';

  /// 「仅外观」的 schema（2026-11-04，用户 m20455 #3）。
  ///
  /// 用户原话：「导出方案功能改为导出课表/仅导出外观」——导出侧拆成两路，
  /// 导入侧仍只有一路（三种 schema 全认），不需要用户先判断文件是哪一种。
  static const String appearanceSchema = 'xiyuan.appearance';
  static const int maxTables = 20;
  static const int maxCourses = 2000;

  static Future<int> exportTables() async {
    final tables = await CourseStorage.loadTables();
    if (tables.isEmpty) throw const CourseTransferException('本机还没有课表');
    final activeId = await CourseStorage.activeTableId();

    final payload = <String, dynamic>{
      'schema': schema,
      'version': formatVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'activeId': activeId,
      'tables': tables.map((t) => t.toJson()).toList(),
    };

    final dir = await getTemporaryDirectory();
    final stamp = DateTime.now()
        .toIso8601String()
        .substring(0, 19)
        .replaceAll(':', '')
        .replaceAll('-', '');
    final file = File('${dir.path}/xiyuan_course_tables_$stamp.json');
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(payload),
      encoding: utf8,
    );

    await Share.shareXFiles(
      [XFile(file.path)],
      text: '掌上锡院 · 课程表方案',
    );
    return tables.length;
  }

  /// 导出「完整方案」：课表 + 外观 + 已存外观方案，一个文件全带走。
  static Future<int> exportBundle() async {
    final tables = await CourseStorage.loadTables();
    final activeId = await CourseStorage.activeTableId();
    final display = await CourseStorage.loadDisplaySettings();
    final presets = await _portablePresets();
    final bindings = <String, dynamic>{};
    for (final table in tables) {
      final binding = await CourseStorage.loadTableAppearance(table.id);
      final name = presets.containsKey(binding.name) ? binding.name : null;
      final overrides = CourseStorage.appearanceOfDisplay(binding.overrides);
      if (name != null || overrides.isNotEmpty) {
        bindings[table.id] = {'name': name, 'overrides': overrides};
      }
    }

    final payload = <String, dynamic>{
      'schema': bundleSchema,
      'version': formatVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'activeId': activeId,
      'tables': tables.map((t) => t.toJson()).toList(),
      'appearance': CourseStorage.appearanceOfDisplay(display),
      'appearancePresets': presets,
      if (bindings.isNotEmpty) 'tableAppearances': bindings,
    };

    final dir = await getTemporaryDirectory();
    final stamp = DateTime.now()
        .toIso8601String()
        .substring(0, 19)
        .replaceAll(':', '')
        .replaceAll('-', '');
    final file = File('${dir.path}/xiyuan_bundle_$stamp.json');
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(payload),
      encoding: utf8,
    );
    await Share.shareXFiles(
      [XFile(file.path)],
      text: '掌上锡院 · 完整方案（课表 + 外观）',
    );
    return tables.length;
  }

  /// 导出「仅外观」：当前显示/外观设置 + 已存外观方案，不含课表。
  ///
  /// 2026-11-04（用户 m20455 #3）：换主题、调完配色想同步到另一台手机时，
  /// 不该连课表一起带走（会覆盖对方已有的课表）。
  static Future<int> exportAppearance() async {
    final display = await CourseStorage.loadDisplayForTable(await CourseStorage.activeTableId());
    final presets = await _portablePresets();

    final payload = <String, dynamic>{
      'schema': appearanceSchema,
      'version': formatVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'appearance': CourseStorage.appearanceOfDisplay(display),
      'appearancePresets': presets,
    };

    final dir = await getTemporaryDirectory();
    final stamp = DateTime.now()
        .toIso8601String()
        .substring(0, 19)
        .replaceAll(':', '')
        .replaceAll('-', '');
    final file = File('${dir.path}/xiyuan_appearance_$stamp.json');
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(payload),
      encoding: utf8,
    );
    await Share.shareXFiles(
      [XFile(file.path)],
      text: '掌上锡院 · 仅外观方案',
    );
    return payload['appearance'] is Map ? (payload['appearance'] as Map).length : 0;
  }

  /// 导入「完整方案」；也兼容只有课表的旧文件。
  ///
  /// 返回 `(tables: 导入课表数, appearance: 是否带入外观)`。
  static Future<({int tables, bool appearance})> importBundle() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: false,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) {
      return (tables: 0, appearance: false);
    }
    final pickedFile = picked.files.first;
    final bytes = pickedFile.bytes ??
        (pickedFile.path == null
            ? null
            : await File(pickedFile.path!).readAsBytes());
    if (bytes == null) throw const CourseTransferException('无法读取文件');

    dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw const CourseTransferException('文件不是有效的 JSON');
    }
    if (decoded is! Map) throw const CourseTransferException('文件结构不正确');
    final map = Map<String, dynamic>.from(decoded);

    final sch = '${map['schema'] ?? ''}';
    if (sch != schema && sch != bundleSchema && sch != appearanceSchema) {
      throw const CourseTransferException('不是掌上锡院的方案文件');
    }
    final version = (map['version'] as num?)?.toInt() ?? 0;
    if (version != formatVersion) {
      throw CourseTransferException('方案版本不支持：$version');
    }

    final rawTables = map['tables'];
    final tables = <CourseTable>[];
    if (rawTables is List && rawTables.isNotEmpty) {
      if (rawTables.length > maxTables) {
        throw const CourseTransferException('课表数量超过上限');
      }
      var courseCount = 0;
      for (final raw in rawTables) {
        final table = CourseTable.fromJson(raw);
        if (table == null) continue;
        courseCount += table.courses.length;
        if (courseCount > maxCourses) {
          throw const CourseTransferException('课程数量超过上限');
        }
        tables.add(table);
      }
      if (tables.isEmpty) throw const CourseTransferException('没有可导入的课表');
    } else if (rawTables != null && rawTables is! List) {
      throw const CourseTransferException('课表方案格式不正确');
    }

    // 先校验整份课表内容，再修改本机外观。
    final imported = await _importPortableAppearance(map, forActiveTable: tables.isEmpty);
    final appliedAppearance = imported.count > 0;
    if (tables.isEmpty && !appliedAppearance) {
      throw const CourseTransferException('方案里没有课表，也没有外观');
    }
    final bindings = map['tableAppearances'];
    final presets = bindings is Map ? await CourseStorage.loadAppearancePresets()
        : const <String, Map<String, dynamic>>{};

    final idMap = <String, String>{};
    for (final table in tables) {
      final newId = await CourseStorage.createTable(
        name: table.name,
        courses: table.courses,
        semesterStart: table.semesterStart,
        semesterStartSource: table.semesterStartSource,
        kind: table.kind,
      );
      idMap[table.id] = newId;
      final binding = bindings is Map ? bindings[table.id] : null;
      final name = binding is Map ? binding['name'] : null;
      final presetName = imported.presetNames[name] ?? name;
      if (binding is Map) {
        final overrides = binding['overrides'];
        await CourseStorage.saveTableAppearance(
          newId,
          presetName is String && presets.containsKey(presetName) ? presetName : null,
          overrides: overrides is Map<String, dynamic>
              ? CourseStorage.appearanceOfDisplay(overrides)
              : const {},
        );
      }
    }
    final wanted = (map['activeId'] ?? '').toString();
    final mapped = idMap[wanted];
    if (mapped != null) await CourseStorage.switchTable(mapped);

    await CourseReminderService.rescheduleAll();
    await WidgetSyncService.syncTodayCourses();
    return (tables: tables.length, appearance: appliedAppearance);
  }

  /// 导入「仅外观」：只把外观设置与已存外观方案搬过来，**一个课表都不碰**。
  ///
  /// 认两种文件：
  /// - `xiyuan.appearance`：`exportAppearance()` 产出的纯外观文件
  /// - `xiyuan.bundle`：完整方案文件，只取里面的 appearance / appearancePresets
  ///
  /// 为什么单独开一个而不是复用 [importBundle]：完整方案文件里带着课表，
  /// 用户如果只想先看看这套配色，用 importBundle 会顺手把课表也写进去、
  /// 覆盖掉对方已有的课表。这个函数保证「导入外观」这件事没有课表副作用。
  ///
  /// 返回带入的外观项数（0 表示文件里没有外观）。
  static Future<int> importAppearance() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: false,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return 0;

    final pickedFile = picked.files.first;
    final bytes = pickedFile.bytes ??
        (pickedFile.path == null
            ? null
            : await File(pickedFile.path!).readAsBytes());
    if (bytes == null) throw const CourseTransferException('无法读取文件');

    dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw const CourseTransferException('文件不是有效的 JSON');
    }
    if (decoded is! Map) throw const CourseTransferException('文件结构不正确');
    final map = Map<String, dynamic>.from(decoded);

    final sch = '${map['schema'] ?? ''}';
    if (sch != appearanceSchema && sch != bundleSchema) {
      throw const CourseTransferException('这不是外观方案文件');
    }
    final version = (map['version'] as num?)?.toInt() ?? 0;
    if (version != formatVersion) {
      throw CourseTransferException('方案版本不支持：$version');
    }

    final applied = (await _importPortableAppearance(map, forActiveTable: true)).count;

    if (applied == 0) {
      throw const CourseTransferException('文件里没有外观设置');
    }
    return applied;
  }

  static Future<Map<String, Map<String, dynamic>>> _portablePresets() async {
    final presets = await CourseStorage.loadAppearancePresets();
    return presets.map((name, value) =>
        MapEntry(name, CourseStorage.appearanceOfDisplay(value)));
  }

  static Future<({int count, Map<String, String> presetNames})>
      _importPortableAppearance(Map<String, dynamic> map,
          {required bool forActiveTable}) async {
    final appearance = map['appearance'];
    final patch = appearance is Map
        ? CourseStorage.appearanceOfDisplay(Map<String, dynamic>.from(appearance))
        : <String, dynamic>{};
    final presets = await CourseStorage.loadAppearancePresets();
    final importedNames = <String, String>{};
    if (map['appearancePresets'] case final Map raw) {
      for (final entry in raw.entries) {
        final value = entry.value;
        final name = entry.key;
        if (value is! Map || name is! String || name.trim().isEmpty) continue;
        final portable = CourseStorage.appearanceOfDisplay(Map<String, dynamic>.from(value));
        if (portable.isEmpty) continue;
        var target = name;
        var n = 2;
        while (presets.containsKey(target) &&
            jsonEncode(CourseStorage.appearanceOfDisplay(presets[target]!)) !=
                jsonEncode(portable)) {
          target = '$name ($n)';
          n++;
        }
        presets.putIfAbsent(target, () => portable);
        importedNames[name] = target;
      }
      if (importedNames.isNotEmpty) await CourseStorage.saveAppearancePresets(presets);
    }
    if (patch.isNotEmpty) {
      final id = forActiveTable ? await CourseStorage.activeTableId() : null;
      final binding = id == null ? null : await CourseStorage.loadTableAppearance(id);
      if (id != null && binding != null &&
          (binding.overrides.isNotEmpty || presets.containsKey(binding.name))) {
        final overrides = CourseStorage.applyAppearance(binding.overrides, patch);
        await CourseStorage.saveTableAppearance(id, binding.name, overrides: overrides);
      } else {
        final display = await CourseStorage.loadDisplaySettings();
        await CourseStorage.saveDisplaySettings(CourseStorage.applyAppearance(display, patch));
      }
    }
    return (count: patch.length + importedNames.length, presetNames: importedNames);
  }

  static Future<int> importTables() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: false,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return 0;

    // 用 `.first` 而不是 `.single`：后端允许一次选中多个文件时，`.single`
    // 会抛 StateError，被外层 catch 成「导入失败，请确认文件来自掌上锡院」，
    // 文案完全指错方向。
    final pickedFile = picked.files.first;
    final bytes = pickedFile.bytes ??
        (pickedFile.path == null
            ? null
            : await File(pickedFile.path!).readAsBytes());
    if (bytes == null) throw const CourseTransferException('无法读取文件');

    dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw const CourseTransferException('文件不是有效的 JSON');
    }
    if (decoded is! Map) throw const CourseTransferException('文件结构不正确');

    final map = Map<String, dynamic>.from(decoded);
    if (map['schema'] != schema) {
      throw const CourseTransferException('不是掌上锡院的课表方案文件');
    }
    final version = (map['version'] as num?)?.toInt() ?? 0;
    if (version != formatVersion) {
      throw CourseTransferException('方案版本不支持：$version');
    }

    final rawTables = map['tables'];
    if (rawTables is! List || rawTables.isEmpty) {
      throw const CourseTransferException('方案里没有课表');
    }
    if (rawTables.length > maxTables) {
      throw const CourseTransferException('课表数量超过上限');
    }

    final tables = <CourseTable>[];
    var courseCount = 0;
    for (final raw in rawTables) {
      final table = CourseTable.fromJson(raw);
      if (table == null) continue;
      courseCount += table.courses.length;
      if (courseCount > maxCourses) {
        throw const CourseTransferException('课程数量超过上限');
      }
      tables.add(table);
    }
    if (tables.isEmpty) throw const CourseTransferException('没有可导入的课表');

    final idMap = <String, String>{};
    for (final table in tables) {
      final newId = await CourseStorage.createTable(
        name: table.name,
        courses: table.courses,
        semesterStart: table.semesterStart,
        semesterStartSource: table.semesterStartSource,
        kind: table.kind,
      );
      idMap[table.id] = newId;
    }

    final wanted = (map['activeId'] ?? '').toString();
    final mapped = idMap[wanted];
    if (mapped != null) {
      await CourseStorage.switchTable(mapped);
    }
    // 🔴 导入后必须联动：`CourseStorage.createTable/switchTable` 的注释明确写了
    // 「切完要由调用方负责联动（小组件 / 提醒 / 首页）」，此前没做 ——
    // 用户导入一张带早上 8 点课的课表，上课提醒却还是上一张表的，或者干脆没有。
    await CourseReminderService.rescheduleAll();
    await WidgetSyncService.syncTodayCourses();
    if (kDebugMode) {
      debugPrint('[course transfer] imported ${tables.length} tables');
    }
    return tables.length;
  }
}

class CourseTransferException implements Exception {
  const CourseTransferException(this.message);
  final String message;

  @override
  String toString() => message;
}
