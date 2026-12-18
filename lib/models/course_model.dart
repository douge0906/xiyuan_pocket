import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// 一学期最大周数（原 `course_table_home_page` 的 `_maxWeeks`）。
///
/// 放在模型层是为了让「周次解析」「课表网格页数」「表单 chip 列表」共用
/// 同一个值 —— 之前 `course_storage.dart` 的冲突检测写死 `w <= 20`、
/// `course_day_header.dart` 的周次列表写死 `25`，各自漂移。
const int kMaxCourseWeeks = 25;

/// 默认显示周数（2026-11-04 用户 m19892 #4）。
///
/// 各校一学期普遍 19~21 周；原来固定按 [kMaxCourseWeeks] 25 页渲染，
/// 后面 4~6 页永远是空的。用户在课表设置里可 16~25 调。
const int kDefaultWeekCount = 20;

/// 课程来源：manual（自主添加）/ server（教务系统导入）
/// 课程来源。
///
/// 🔴 三者语义必须严格区分，因为 [CourseStorage.mergeServerCoursesInto] 用
///    「先删 server、再放入本次教务结果」来合并 —— 一旦把「导入的课」也标成
///    [server]，用户下次登录自动同步时那门课会被**静默删掉**（不报错、不提示，
///    只是课表少了几门）。
/// - [manual]：用户手动新增/编辑
/// - [server]：教务系统当次同步抓来的（唯一会被同步替换的一类）
/// - [imported]：从 PDF 课表 / 实验课系统导入的（同步时必须原样保留）
enum CourseSource { manual, server, imported }

/// 周次类型（v2.0.7）：解决"1-16周(单)"写法繁琐的问题，改为选项式。
enum CourseWeekType {
  /// 每周都上（不限制单双）
  every,

  /// 单周上
  odd,

  /// 双周上
  even,
}

/// 上课规律（v2.0.7）：
/// - fixed：固定某天某节（用 weekday 指定周几）
/// - daily：每天的同一节都上（weekday 忽略）
/// - workday：工作日（周一~周五）同一节都上（weekday 忽略）
enum CoursePattern { fixed, daily, workday }

extension CourseWeekTypeX on CourseWeekType {
  String get label => switch (this) {
        CourseWeekType.every => '每周',
        CourseWeekType.odd => '单周',
        CourseWeekType.even => '双周',
      };

  /// 与旧文本格式互转："1-16周(单)" 里的 (单)/(双)
  static CourseWeekType fromOldText(String? raw) {
    final text = (raw ?? '').toLowerCase();
    if (text.contains('单')) return CourseWeekType.odd;
    if (text.contains('双')) return CourseWeekType.even;
    return CourseWeekType.every;
  }
}

extension CoursePatternX on CoursePattern {
  String get label => switch (this) {
        CoursePattern.fixed => '固定',
        CoursePattern.daily => '每天',
        CoursePattern.workday => '工作日',
      };
}

/// 解析周次描述，返回该课程在哪些「周数」上课。
/// 支持格式：
///   - "1-16周" / "1-16" => 1,2,3,...,16
///   - "2-17周(单)" / "2-17(单)" => 2,4,6,...,16（单周）
///   - "8-11周(双)" / "8-11(双)" => 8,10（双周）
///   - "13周" => 13
///   - 多个区间用逗号/分号/空格分隔："1-8周,10-16周"
///   - 全角括号「（单）」、前缀「第」、全角破折号「—」、波浪号「~」
/// 解析失败返回 null，表示"不限制周次"（每周都显示）。
///
/// 🔴 2026-11-04 修（子智能体 c940b976 报告）：
///    原来只认半角 `(单)`，遇到教务处下发的 `1-16周（单）` 会**整段解析
///    失败并 continue**，最后 `result` 为空 → 返回 null → 而 null 的语义是
///    「每周都上」。结果就是单周课变成每周都上，一周凭空多出一倍的课。
///    现在先把全角括号 / 「第」/ 破折号 / 波浪号归一化再解析。
Set<int>? parseWeeks(String? raw) {
  final text = normalizeWeeksText(raw ?? '');
  if (text.isEmpty) return null;

  final result = <int>{};
  final parts = text.split(RegExp(r'[,，;；\s]+'));
  final rangeRe = RegExp(r'^(\d+)(?:\s*-\s*(\d+))?\s*(?:周|)\s*(?:\((单|双)\))?$');

  for (final part in parts) {
    final t = part.trim();
    if (t.isEmpty) continue;
    final m = rangeRe.firstMatch(t);
    if (m == null) continue;
    final start = int.parse(m.group(1)!);
    final endStr = m.group(2);
    final end = endStr == null ? start : int.parse(endStr);
    final parity = m.group(3); // 单 / 双 / null

    // 🔴 2026-11-04 审查 P3：原来不设上下限，教务下发「0周」或
    //    「25-40周」时会造出 {0} / {25..40} 这类永不匹配的周集合 ——
    //    `isActiveOnWeek` 永远 false，课程存进去了但任何一周都不显示，
    //    用户只会觉得「课少了」。而课表最多只到 25 周。
    if (start > end || end < 1 || start > kMaxCourseWeeks) continue;
    final from = start < 1 ? 1 : start;
    final to = end > kMaxCourseWeeks ? kMaxCourseWeeks : end;

    for (int w = from; w <= to; w++) {
      if (parity == '单' && w.isEven) continue;
      if (parity == '双' && w.isOdd) continue;
      result.add(w);
    }
  }

  return result.isEmpty ? null : result;
}

/// 把各种「周次写法」归一化成 [parseWeeks] 认的形式。
///
/// 单独抽出来是因为它还要给「无法解析时要报出来」的判断复用：
/// 归一化后仍解析不出任何一段，说明教务这次下发的格式我们没见过。
String normalizeWeeksText(String raw) {
  return raw
      .replaceAll('（', '(')
      .replaceAll('）', ')')
      .replaceAll('第', '')
      .replaceAll('—', '-')
      .replaceAll('–', '-')
      .replaceAll('～', '-')
      .replaceAll('~', '-')
      .replaceAll('　', ' ') // 全角空格
      .trim();
}

/// 将一组「周数」格式化为标准文本（与 [parseWeeks] 互转）。
/// 例如 {1..16} → "1-16周"；{1,2,3,5,6,7} → "1-3周,5-7周"。
String formatWeeks(Set<int> weeks) {
  if (weeks.isEmpty) return '';
  final sorted = weeks.toList()..sort();
  final ranges = <String>[];
  int start = sorted.first;
  int prev = sorted.first;
  for (int i = 1; i < sorted.length; i++) {
    final w = sorted[i];
    if (w == prev + 1) {
      prev = w;
      continue;
    }
    ranges.add(start == prev ? '$start周' : '$start-$prev周');
    start = w;
    prev = w;
  }
  ranges.add(start == prev ? '$start周' : '$start-$prev周');
  return ranges.join(',');
}

/// 单门课程模型
class Course {
  final List<int> exceptions;
  /// 已移至其他时段的例外，不能作为停课在原格恢复。
  final List<int> moved;
  bool isSuspended(int day, int week) {
    final key = week * 10 + day;
    return exceptions.contains(key) && !moved.contains(key) &&
        copyWith(exceptions: const []).occursOn(day, week);
  }
  final String id;
  final String name;
  final String teacher;
  final String classroom;

  /// 班级/班级组（OCR 的「班级名称」列、实验系统的 `BJMC`）。
  ///
  /// 空串 = 未知（普通手工课、没识别到班级的图片都走这个默认值）。
  /// 同一门课可能对应多个班（如 `25电气1、25电气2、25电气3`），这里保留
  /// 原字符串，不在模型层拆成多条，避免把一门合班课拆散。
  final String className;

  /// 学年，形如 `2026-2027`；空串 = 未知。
  final String academicYear;

  /// 学期，`第一学期` / `第二学期`；空串 = 未知。
  final String academicTerm;

  /// 实验系统里的原始实验室名（仅实验课导入使用，普通课为空）。
  ///
  /// 用来做稳定的导入去重键：对照表把「电路实验室」换成「D1-101」后，
  /// 原始名不变，重复导入仍能命中同一条课程；用户在候选卡上改教室也不会
  /// 生成第二条课程。
  final String sourcePlace;

  final int weekday; // 1=周一 ... 7=周日（pattern=fixed 时有效）
  final int startSlot; // 起始节次 1..12
  final int endSlot; // 结束节次 1..12
  final String weeks; // 周次描述，如 "1-16周" / "1-16周(单)"（旧格式，兼容保留）
  final int colorValue; // 卡片主题色（Color.value）
  final CourseSource source;

  /// v2.0.7：单/双周选项（默认每周）
  final CourseWeekType weekType;

  /// v2.0.7：固定某天 / 每天 / 工作日
  final CoursePattern pattern;

  const Course({
    required this.id,
    required this.name,
    this.teacher = '',
    this.classroom = '',
    this.className = '',
    this.academicYear = '',
    this.academicTerm = '',
    this.sourcePlace = '',
    required this.weekday,
    required this.startSlot,
    required this.endSlot,
    this.weeks = '',
    required this.colorValue,
    this.source = CourseSource.manual,
    this.weekType = CourseWeekType.every,
    this.exceptions = const [],
    this.moved = const [],
    this.pattern = CoursePattern.fixed,
  });

  Course copyWith({
    List<int>? exceptions,
    List<int>? moved,
    String? id,
    String? name,
    String? teacher,
    String? classroom,
    String? className,
    String? academicYear,
    String? academicTerm,
    String? sourcePlace,
    int? weekday,
    int? startSlot,
    int? endSlot,
    String? weeks,
    int? colorValue,
    CourseSource? source,
    CourseWeekType? weekType,
    CoursePattern? pattern,
  }) {
    return Course(
      exceptions: exceptions ?? this.exceptions,
      moved: moved ?? this.moved,
      id: id ?? this.id,
      name: name ?? this.name,
      teacher: teacher ?? this.teacher,
      classroom: classroom ?? this.classroom,
      className: className ?? this.className,
      academicYear: academicYear ?? this.academicYear,
      academicTerm: academicTerm ?? this.academicTerm,
      sourcePlace: sourcePlace ?? this.sourcePlace,
      weekday: weekday ?? this.weekday,
      startSlot: startSlot ?? this.startSlot,
      endSlot: endSlot ?? this.endSlot,
      weeks: weeks ?? this.weeks,
      colorValue: colorValue ?? this.colorValue,
      source: source ?? this.source,
      weekType: weekType ?? this.weekType,
      pattern: pattern ?? this.pattern,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'teacher': teacher,
        'classroom': classroom,
        'className': className,
        'academicYear': academicYear,
        'academicTerm': academicTerm,
        'sourcePlace': sourcePlace,
        'weekday': pattern == CoursePattern.fixed
            ? weekday
            : (pattern == CoursePattern.daily ? 0 : -1),
        'startSlot': startSlot,
        'endSlot': endSlot,
        'weeks': weeks,
        'colorValue': colorValue,
        'source': source.name,
        if (exceptions.isNotEmpty) 'exceptions': exceptions,
        if (moved.isNotEmpty) 'moved': moved,
        'weekType': weekType.name,
        'pattern': pattern.name,
      };

  factory Course.fromJson(Map<String, dynamic> json) {
    final weekTypeRaw = (json['weekType'] as String?) ?? '';
    final patternRaw = (json['pattern'] as String?) ?? '';
    final weekday = (json['weekday'] as num?)?.toInt() ?? 1;
    // v2.4.0：id 宽松解析——历史上 `json['id'] as String` 会在脏数据上抛异常，
    // 被上层 catch 吞掉后整份课表被清空。缺失/非字符串时用字段指纹生成稳定 id。
    var id = (json['id'] ?? '').toString().trim();
    if (id.isEmpty) {
      id =
          'legacy_${_stableHash('${json['name']}|$weekday|${json['startSlot']}|${json['weeks']}')}';
    }
    // 🔴 v1.0.9：节次夹到 1..12 且 end >= start。
    //    此前脏数据（0 / 13 / 99）会让课表网格 `blocks.indexWhere(...)` 返回 -1，
    //    那门课被静默丢弃 —— 存进了课表但格子上看不见，用户只会觉得「课少了」。
    final rawStart = (json['startSlot'] as num?)?.toInt() ?? 1;
    final rawEnd = (json['endSlot'] as num?)?.toInt() ?? 1;
    final startSlot = rawStart.clamp(1, 12);
    final endSlot = rawEnd.clamp(startSlot, 12);
    return Course(
      id: id,
      name: (json['name'] as String?) ?? '',
      teacher: (json['teacher'] as String?) ?? '',
      classroom: (json['classroom'] as String?) ?? '',
      className: (json['className'] as String?) ?? '',
      academicYear: (json['academicYear'] as String?) ?? '',
      academicTerm: (json['academicTerm'] as String?) ?? '',
      sourcePlace: (json['sourcePlace'] as String?) ?? '',
      weekday: weekday,
      startSlot: startSlot,
      endSlot: endSlot,
      weeks: (json['weeks'] as String?) ?? '',
      colorValue: (json['colorValue'] as num?)?.toInt() ?? 0xFF667EEA,
      source: CourseSource.values.firstWhere(
        (e) => e.name == json['source'],
        orElse: () => CourseSource.manual,
      ),
      moved: json['moved'] is List
          ? (json['moved'] as List).whereType<int>().toList()
          : const [],
      exceptions: json['exceptions'] is List
          ? (json['exceptions'] as List).whereType<int>().toList()
          : const [],
      weekType: CourseWeekType.values.firstWhere(
        (e) => e.name == weekTypeRaw,
        orElse: () =>
            CourseWeekTypeX.fromOldText((json['weeks'] as String?) ?? ''),
      ),
      pattern: CoursePattern.values.firstWhere(
        (e) => e.name == patternRaw,
        orElse: () {
          // 旧数据兼容：weekday=0 每天 / -1 工作日 / 其余固定
          if (weekday == 0) return CoursePattern.daily;
          if (weekday == -1) return CoursePattern.workday;
          return CoursePattern.fixed;
        },
      ),
    );
  }

  /// 当前课程在指定周是否上课（v2.0.7：单/双周选项与旧文本格式都支持）。
  bool isActiveOnWeek(int week) {
    if (pattern == CoursePattern.fixed &&
        exceptions.contains(week * 10 + weekday)) {
      return false;
    }
    if (weekType == CourseWeekType.odd && week.isEven) return false;
    if (weekType == CourseWeekType.even && week.isOdd) return false;
    final set = parseWeeks(weeks);
    if (set == null) return true;
    return set.contains(week);
  }

  /// 该课程是否在 [weekday]（1=周一..7=周日）的教学周 [week] 当天上课。
  /// v2.3.1：唯一真相源——课表页/上课提醒/桌面小组件共用，
  /// 此前同一段 switch 判定在三个文件各有一份拷贝。
  bool occursOn(int weekday, int week) {
    if (exceptions.contains(week * 10 + weekday)) return false;
    if (week < 1 || week > kMaxCourseWeeks || !isActiveOnWeek(week)) {
      return false;
    }
    return switch (pattern) {
      CoursePattern.fixed => this.weekday == weekday,
      CoursePattern.daily => true,
      CoursePattern.workday => weekday >= 1 && weekday <= 5,
    };
  }
}

/// 课程表调色板：复刻参考 App A（掌上徐工）的 24 色浅色调色板。
const List<int> coursePalette = [
  0xFFF8D2D7, // 粉红
  0xFFD2E5F8, // 浅蓝
  0xFFD2F0E5, // 薄荷
  0xFFF8F3D2, // 奶黄
  0xFFE5D2F8, // 浅紫
  0xFFF8E5D2, // 蜜桃
  0xFFF2C6D0, // 玫瑰
  0xFFC6E0F2, // 天蓝
  0xFFC6F2E0, // 青绿
  0xFFF2F0C6, // 浅黄
  0xFFE0C6F2, // 藕紫
  0xFFF2E0C6, // 杏色
  0xFFEBBFC9, // 豆沙
  0xFFBFD8EB, // 雾蓝
  0xFFBFEBDC, // 湖绿
  0xFFEBE8BF, // 橄榄黄
  0xFFD8BFEB, // 丁香
  0xFFEBD8BF, // 卡其
  0xFFF6D9DF, // 樱粉
  0xFFD9EAF6, // 冰蓝
  0xFFD9F6EC, // 嫩绿
  0xFFF6F4D9, // 奶白
  0xFFEAD9F6, // 薰衣草
  0xFFF6EAD9, // 浅棕
];

/// 旧版饱和调色板：仅用于一次性迁移到浅色调色板。
const List<int> coursePaletteLegacy = [
  0xFF667EEA,
  0xFF764BA2,
  0xFF10B981,
  0xFF3B82F6,
  0xFFEC4899,
  0xFF14B8A6,
  0xFF8B5CF6,
  0xFFF97316,
  0xFF0EA5E9,
  0xFFEF4444,
  0xFF22C55E,
  0xFFA855F7,
];

/// 旧版饱和色迁移到复刻 App A 的浅色调色板（按索引对应），其余颜色原样返回。
int migrateCourseColor(int value) {
  final idx = coursePaletteLegacy.indexOf(value);
  if (idx >= 0 && idx < coursePalette.length) return coursePalette[idx];
  return value;
}

// ---------------- 自动分色：暖色优先（v1.7.1）----------------
//
// 用户要求：「优化色彩的随机化，暖色优先」。
//
// 按色相把调色板劈成两组（各 12 色）：暖色 = 红/橙/黄/粉系（hue 落在 300°~60°），
// 其余为冷色 = 蓝/绿/紫系。**单独列出而不是复用调色板顺序** ——
// 调色板的顺序是给课程表单那 24 个色点看的，不该被分配策略绑住。

/// 暖色 12 色（粉 / 玫瑰 / 豆沙 / 樱粉 / 奶黄 / 浅黄 / 橄榄黄 / 奶白 / 蜜桃 / 杏色 / 卡其 / 浅棕）。
const List<int> courseWarmColors = <int>[
  0xFFF8D2D7, // 粉红
  0xFFF2C6D0, // 玫瑰
  0xFFEBBFC9, // 豆沙
  0xFFF6D9DF, // 樱粉
  0xFFF8F3D2, // 奶黄
  0xFFF2F0C6, // 浅黄
  0xFFEBE8BF, // 橄榄黄
  0xFFF6F4D9, // 奶白
  0xFFF8E5D2, // 蜜桃
  0xFFF2E0C6, // 杏色
  0xFFEBD8BF, // 卡其
  0xFFF6EAD9, // 浅棕
];

/// 冷色 12 色（浅蓝 / 天蓝 / 雾蓝 / 冰蓝 / 薄荷 / 青绿 / 湖绿 / 嫩绿 / 浅紫 / 藕紫 / 丁香 / 薰衣草）。
const List<int> courseCoolColors = <int>[
  0xFFD2E5F8, // 浅蓝
  0xFFC6E0F2, // 天蓝
  0xFFBFD8EB, // 雾蓝
  0xFFD9EAF6, // 冰蓝
  0xFFD2F0E5, // 薄荷
  0xFFC6F2E0, // 青绿
  0xFFBFEBDC, // 湖绿
  0xFFD9F6EC, // 嫩绿
  0xFFE5D2F8, // 浅紫
  0xFFE0C6F2, // 藕紫
  0xFFD8BFEB, // 丁香
  0xFFEAD9F6, // 薰衣草
];

/// 按课程名自动分色（v1.7.1：**暖色优先**）。
///
/// 做法：3 份里 2 份落到暖色组、1 份落到冷色组 ——
/// 整张课表偏暖但不至于清一色暖，同色组内仍靠哈希分散（不会全班一个色）。
///
/// ⚠️ 只影响**新分配**的颜色：已有课程的颜色是建档时写死在 `colorValue` 里的，
///    不迁移、不变色（老用户升级后课表不会突然换色）。
int colorForName(String name) {
  if (name.isEmpty) return coursePalette.first;
  final h = name.hashCode.abs();
  final pool = (h % 3 == 0) ? courseCoolColors : courseWarmColors;
  return pool[(h ~/ 3) % pool.length];
}

// ---------------- 课节色块「色彩方案」（v1.6.9，2026-10-13）----------------
//
// 用户需求：「课节色块提供不同色彩方案」。v1.7.1 起名字统一为
// **方案一 / 方案二 / wakeup**（不再叫「默认色彩 / 清淡 / 鲜明」）。
//
// 🔴 关键设计：方案只在**渲染期**转换，绝不写回 `course.colorValue`。
//    这样切方案立即全局生效、随时切回来，也完全不需要数据迁移；
//    而课程本身的「主题色」选择（课程表单词选的那 24 色）保持原样不动。
//
// ⚠️ 存储值仍是枚举的 `name`（standard/soft/vivid）——**改 label 不动 name**，
//    老用户已选的方案不会因为改名而丢失。
// 2026-11-04（用户 m20950 #2）：「把现在的默认方案二放置到第一位，也就是方案一」。
// 只调**枚举顺序与 label**，`name`（standard/soft/vivid）一个字都没动 ——
// 存储里落的是 name，老用户已选的方案不会因为改名而丢失。
// `values` 的顺序就是设置页色卡的排列顺序，所以 soft 必须在最前。
enum CourseColorScheme {
  soft('方案一'),
  standard('方案二'),
  vivid('wakeup');

  const CourseColorScheme(this.label);

  /// 设置页展示用的名字。
  final String label;

  /// 从存储值解析（容错：未知/缺失一律回落默认方案 soft）。
  ///
  /// 2026-11-04（m20950 #2）：默认方案已改成 soft（现「方案一」），
  /// 所以兜底也从 standard 改成 soft —— 否则「没有 scheme 字段」的老数据
  /// 会落到排在第二位的那一档，与 `defaultDisplaySettings()` 的 `'soft'` 打架。
  static CourseColorScheme parse(Object? v) {
    final s = '$v';
    for (final e in values) {
      if (e.name == s) return e;
    }
    return CourseColorScheme.soft;
  }
}

/// 按方案把课程「主题色」转换成最终底色（同色相调整饱和度 / 亮度）。
///
/// 2026-10-16：方案二 / 三 的变换**按参考截图实测的 S/L 重定** ——
/// 参考色块的 HSL 均值：图1（方案二）S≈0.85 / L≈0.82，图2（方案三）S≈0.89 / L≈0.75，
/// 而本调色板均值 S≈0.73 / L≈0.90 ⇒ 两个方案都是「提饱和 + 压明度」，
/// 方案三提得更多、压得更实。
/// 课程沿用原始色号，切换配色无需改课表数据。
const _chalkPalette = [
  0xFFEAA1B4,
  0xFF83ADF9,
  0xFF65C4BB,
  0xFFEAB776,
  0xFFBEA9F6,
  0xFFE98D76,
  0xFFEF7C9B,
  0xFF7CB9F0,
  0xFF62C4A6,
  0xFFECBB63,
  0xFFA893EC,
  0xFFEBA36F,
  0xFFE37695,
  0xFF6398CC,
  0xFF6FCBD6,
  0xFFB0C670,
  0xFF947DCB,
  0xFFD68B65,
  0xFFF296AB,
  0xFF89B8E1,
  0xFF83CBB7,
  0xFFE2C184,
  0xFFC399E0,
  0xFFF39E84,
];

Color courseColorFor(int colorValue, CourseColorScheme scheme,
    {bool chalk = false}) {
  if (chalk && scheme == CourseColorScheme.vivid) {
    final index = coursePalette.indexOf(colorValue);
    if (index >= 0) return Color(_chalkPalette[index]);
  }
  final base = Color(colorValue);
  switch (scheme) {
    case CourseColorScheme.standard:
      // 方案一（2026-10-16 用户：「颜色变深一点」）：在**原始调色板**上轻轻加深一档，
      // 幅度明显小于方案二 / 三 —— 保证一眼仍认得出「这是课程原色」。
      return _shiftColor(base, satScale: 1.10, darken: 0.08);
    case CourseColorScheme.soft:
      // 方案二（复刻参考图 1）。
      // 2026-11-04（m18409 #3）：用户反馈首次进入课表时块的色彩**太淡**
      // （「提高首次进入课程表页面提供的色彩的饱和度」）。原参数
      // 饱和 ×1.16 / 明度 ×0.91，在浅色背景上看着发灰。
      // 提到 ×1.30 / ×0.88 —— 同色相，明显更实，但仍不是方案三那种浓艳。
      return _shiftColor(base, satScale: 1.30, darken: 0.12);
    case CourseColorScheme.vivid:
      // 方案三（复刻参考图 2）：饱和 ×1.22、明度 ×0.84
      return _shiftColor(base, satScale: 1.22, darken: 0.16);
  }
}

/// 非本周课程的「淡灰」底色（v1.6.9；2026-10-16 两轮调整）：
///  · 饱和度归零 → 灰；
///  · **保留原色明暗差异**（原色深的课灰得更深一点，看得出是哪门课，而不是一团灰）；
///  · [dim] =「非本周课程淡化」滑杆（0.45~0.85，越大越淡）控制整体灰的深浅。
///
/// 2026-10-16（第一轮）用户：「颜色灰白虚度增加」→ 整体提亮、更接近纸白；
/// 2026-10-16（第二轮）用户：「滑杆无法真正调节，或者调节基本无效」「默认再降低一点」：
///  · 上一版浅色模式在**全量程内只走了 0.055 亮度**（≈14 个灰阶），肉眼几乎看不出变化
///    ⇒ 现在放大到 **0.185（≈47 个灰阶）**：dim 0.45 → `#CC`、0.85 → `#FA`，一眼看得出；
///  · 默认档（dim 0.75）从 `#EC` 再调淡到 **`#EF`**；
///  · 深色模式同样从 0.075 放大到 0.14。
Color otherWeekGrayFor(Color base, double dim, bool isDark) {
  final src = HSLColor.fromColor(base);
  // 原色亮度 → 灰度偏移：原色越深，灰也越深（浅色调色板亮度约 0.83~0.95）
  final tone = ((0.96 - src.lightness) / 0.22).clamp(0.0, 1.0);
  final fade = ((dim - 0.45) / 0.40).clamp(0.0, 1.0); // 0 = 最明显，1 = 最淡
  final l = isDark
      // 深色模式：目标灰 #29~#4D（比页面底色略亮，看得出有块）
      ? 0.30 - 0.14 * fade - tone * 0.05
      // 浅色模式：目标灰 #CC~#FA（默认档 ≈ #EF）
      : 0.80 + 0.185 * fade - tone * 0.09;
  return HSLColor.fromAHSL(1, 0, 0, l.clamp(0.05, 0.98)).toColor();
}

/// 同色相下调整饱和度 / 亮度。[satScale] 1 = 原样；[lighten] / [darken] 二选一。
Color _shiftColor(
  Color c, {
  required double satScale,
  double lighten = 0,
  double darken = 0,
}) {
  final hsl = HSLColor.fromColor(c);
  final s = (hsl.saturation * satScale).clamp(0.0, 1.0);
  var l = hsl.lightness;
  if (lighten > 0) l = l + (1 - l) * lighten;
  if (darken > 0) l = l * (1 - darken);
  return HSLColor.fromAHSL(1, hsl.hue, s, l.clamp(0.0, 1.0)).toColor();
}

/// 根据背景色亮度返回合适的文字颜色
Color textOnColor(Color bg) {
  // 相对亮度（Rec. 601）
  final luminance = 0.299 * bg.r + 0.587 * bg.g + 0.114 * bg.b;
  return luminance > 0.62 ? AppTheme.textPrimaryLight : Colors.white;
}

/// FNV-1a 稳定哈希（非负）：为缺失 id 的历史课程生成**跨运行稳定**的 id。
/// 不能直接用 [Object.hashCode]——Map/String 的 hashCode 在部分实现下不稳定，
/// 会导致同一门课每次启动换 id，进而重复导入。
int _stableHash(String source) {
  var hash = 0x811c9dc5;
  for (final unit in source.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

/// 一门「教务课」与一门「本地课」的时间冲突（2026-10-13，任务三）。
///
/// 场景：同步/手动刷新时，教务下来的课与课表里已有的课（通常是手动加的）
/// 在**同一时段**撞上 —— 现实里很常见（重修、跨专业选修、教务发布时间差）。
/// 冲突不自动决定谁去谁留，交给用户：见课表页的冲突弹窗。
class CourseConflict {
  const CourseConflict({required this.server, required this.local});

  /// 本次从教务抓到的课。
  final Course server;

  /// 课表里原本就有的课（非教务来源，通常是手动添加的）。
  final Course local;

  /// 「周三 第 3-4 节」——弹窗直接展示用。
  String get timeLabel {
    const days = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final d = (server.weekday >= 1 && server.weekday <= 7)
        ? days[server.weekday - 1]
        : '';
    return '$d 第 ${server.startSlot}-${server.endSlot} 节';
  }
}
