part of 'sygl_client.dart';

class _LabScheduleText {
  const _LabScheduleText(
      [this.weekday = 0,
      this.startSlot = 0,
      this.endSlot = 0,
      this.weeks = '']);
  final int weekday;
  final int startSlot;
  final int endSlot;
  final String weeks;
}

class _MenuLink {
  const _MenuLink(this.name, this.link);
  final String name;
  final String link;
}

/// `getRuleManage` 的调用地址（相对站点根）。
///
/// [path] 用来 POST，[page] 用来填 Referer —— 站点按 Referer 判来源，
/// 填成用户中心页也能通，但填栏目页更贴近真实请求。
class _RuleManageEndpoint {
  const _RuleManageEndpoint(this.path, this.page);
  final String path;
  final String page;
}

/// 聚合成一张「课表格」时的累加器。
class _LabGroup {
  _LabGroup({
    required this.name,
    required this.className,
    required this.academicYear,
    required this.academicTerm,
    required this.weekday,
    required this.startSlot,
    required this.endSlot,
    required this.place,
    required this.teacher,
    required this.time,
    required this.code,
  });

  final String name;
  final String className;
  final String academicYear;
  final String academicTerm;
  final int weekday;
  final int startSlot;
  final int endSlot;
  final String place;
  final String teacher;
  final String time;
  final String code;
  final Set<int> weeks = <int>{};
}

/// 一条实验课安排。
class SyglLab {
  const SyglLab({
    required this.name,
    this.code = '',
    this.className = '',
    this.academicYear = '',
    this.academicTerm = '',
    this.place = '',
    this.teacher = '',
    this.time = '',
    this.weekday = 0,
    this.startSlot = 0,
    this.endSlot = 0,
    this.weeks = '',
    this.source = '',
    this.sourcePlace = '',
  });

  final String name;
  final String code;

  /// 实验系统 `BJMC`（班级/合班），空串 = 站点没给。
  final String className;

  /// 由 `SKRQ` 日期推出的学年，如 `2026-2027`。
  final String academicYear;

  /// `第一学期` / `第二学期`。
  final String academicTerm;

  final String place;
  final String teacher;
  final String time;

  /// 0 表示站点没给 / 没解析出来。
  final int weekday;
  final int startSlot;
  final int endSlot;
  final String weeks;

  /// 来自哪个菜单栏目（自检用）。
  final String source;

  /// 实验系统给出的**原始**实验室名。
  ///
  /// [place] 会被「实验室对照表」自动换成人能找的「楼栋+房号」；
  /// 去重签名要用原值，否则同一批实验在换算前后会生成两个 id、重复导入。
  final String sourcePlace;

  SyglLab copyWith({String? place, String? sourcePlace}) => SyglLab(
        name: name,
        code: code,
        className: className,
        academicYear: academicYear,
        academicTerm: academicTerm,
        place: place ?? this.place,
        teacher: teacher,
        time: time,
        weekday: weekday,
        startSlot: startSlot,
        endSlot: endSlot,
        weeks: weeks,
        source: source,
        sourcePlace: sourcePlace ?? this.sourcePlace,
      );

  /// 结束节的安全值。
  /// 兜底策略：结束节不可用时按 1 节处理，绝不让整门课消失。
  int get safeEndSlot =>
      (endSlot >= startSlot && endSlot <= 12) ? endSlot : startSlot;

  bool get hasSchedule =>
      weekday >= 1 && weekday <= 7 && startSlot >= 1 && startSlot <= 12;
}

class SyglLabFetchResult {
  const SyglLabFetchResult({
    required this.labs,
    this.note = '',
    this.menuDump = '',
    this.needRelogin = false,
  });

  final List<SyglLab> labs;

  /// 给用户看的说明（解析了几条、哪一步没通）。
  final String note;

  /// 站点菜单标题，放在自检卡里方便下一次补规则。
  final String menuDump;

  final bool needRelogin;

  bool get isEmpty => labs.isEmpty;
}
