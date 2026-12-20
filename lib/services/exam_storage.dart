import 'storage_service.dart';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 考试本地缓存：把「考试查询」结果存到 SharedPreferences，
/// 供首页「今日概览」计算最近一场考试的倒计时（离线可用，无需每次联网）。
///
/// ## 来源标记（v1.7.x）
/// 每项带 `source`：`server`=教务同步，`manual`=用户手动添加。
/// 同步教务结果时只替换 `server` 项，**手动项原样保留、不被覆盖**；
/// 手动项也可单独删除。旧缓存没有 `source`/`id`，读取时按 `server` 规范化补齐。
class ExamStorage {
  static const String _kExams = 'exam_cache_list';
  static const String _kSemester = 'exam_cache_semester';
  static const String _kUpdatedAt = 'exam_cache_updated_at';

  // 未登录时的手动考试仍保存在本机，已登录的教务数据按账号隔离。
  static String _key(SharedPreferences prefs, String key) {
    final owner = StorageService.accountKey(prefs);
    return owner == null ? key : '${key}_$owner';
  }

  /// 教务同步项来源。
  static const String sourceServer = 'server';

  /// 用户手动添加项来源。
  static const String sourceManual = 'manual';
  static const String sourceChaoxing = 'chaoxing';
  static final revision = ValueNotifier<int>(0);
  static Future<void> _writes = Future.value();

  static Future<T> _write<T>(Future<T> Function() operation) {
    final result = _writes.then((_) => operation());
    _writes = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  static Future<void> _store(List<Map<String, dynamic>> rows,
      {String? semester, bool academic = false, String? expectedOwner, int? expectedRevision}) async {
    final prefs = await SharedPreferences.getInstance();
    if (expectedRevision!=null && expectedRevision!=StorageService.accountRevision.value) {
      throw StateError('账号已切换');
    }
    if (expectedOwner != null &&
        expectedOwner != StorageService.accountKey(prefs)) {
      return;
    }
    final exams = _key(prefs, _kExams);
    final term = _key(prefs, _kSemester);
    final updated = _key(prefs, _kUpdatedAt);
    if (!await prefs.setString(exams, jsonEncode(rows))) {
      throw StateError('考试安排保存失败');
    }
    if (semester != null) await prefs.setString(term, semester);
    if (academic) {
      await prefs.setString(updated, DateTime.now().toIso8601String());
    }
    revision.value++;
  }

  static const _fields = ['name','date','end_date','start_time','end_time','classroom','teacher','raw_time'];

  static Map<String,dynamic> _details(Map<String,dynamic> row) =>
      {for (final k in _fields) if (row.containsKey(k)) k:row[k]};

  static bool adjusted(Map<String,dynamic> row) => row['_localOriginal'] is Map;

  // 学校更新了同一场考试的原始信息时，新安排优先，避免旧的本地修正误导提醒。
  static void _keepEdits(List<Map<String,dynamic>> existing, Map<dynamic,Map<String,dynamic>> fresh) {
    for (final entry in fresh.entries) {
      final row=entry.value..remove('_localOriginal');
      final old=existing.where((e)=>e['id']==entry.key && e['source']==row['source']).firstOrNull;
      if(old==null || !adjusted(old))continue;
      final original=Map<String,dynamic>.from(old['_localOriginal'] as Map);
      if(!mapEquals(original,_details(row)))continue;
      row..addAll(_details(old))..['_localOriginal']=original;
    }
  }

  /// 空补丁表示恢复同步值。校验旧行和账号，避免覆盖编辑期间发生的同步。
  static Future<List<Map<String,dynamic>>> editExam(Map<String,dynamic> before,
      Map<String,String>? patch,{required int revisionAtOpen}) => _write(() async {
    final list=await loadExams();
    final i=list.indexWhere((e)=>e['id']==before['id'] && e['source']==before['source']);
    if(i<0 || revisionAtOpen!=StorageService.accountRevision.value ||
        jsonEncode(list[i])!=jsonEncode(before)) {
      throw StateError('考试安排已变更，请刷新后再修改');
    }
    final row=list[i];
    if(patch==null) {
      if(!adjusted(row))return list;
      final original=Map<String,dynamic>.from(row.remove('_localOriginal') as Map);
      row.removeWhere((k,_)=>_fields.contains(k));
      row.addAll(original);
    } else {
      if (row['source']!=sourceManual) row['_localOriginal']??=_details(row);
      row.addAll(_details(patch));
      row['raw_time']='';
    }
    await _store(list, expectedRevision:revisionAtOpen);
    return list;
  });

  static Future<void> mergeChaoxing(List<Map<String, dynamic>> fresh,
          {required Set<String> retired}) =>
      _write(() async {
        if (fresh.isEmpty && retired.isEmpty) return;
        final byId = {
          for (final item in fresh) item['id'] as String: _normalize(item)
        };
        final rows = await loadExams();
        _keepEdits(rows,byId);
        rows.removeWhere((entry) =>
            entry['source'] == sourceChaoxing &&
            (retired.contains(entry['id']) || byId.containsKey(entry['id'])));
        await _store([...rows, ...byId.values]);
      });

  /// 生成教务项稳定指纹 id（同名同学期同时间视为同一场，便于去重/替换）。
  static String _serverId(Map<String, dynamic> e) {
    String p(String k) => (e[k] ?? '').toString().trim();
    return 'server|${p('name')}|${p('date')}|${p('start_time')}|${p('classroom')}';
  }

  /// 手动项稳定 id。
  static String _manualId() =>
      'manual_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(1 << 30)}';

  /// 规范化单条：补 `source`（缺省 server）与 `id`（旧缓存兼容）。
  static Map<String, dynamic> _normalize(Map<String, dynamic> e) {
    final out = Map<String, dynamic>.from(e);
    final source = (out['source'] ?? '').toString().trim();
    out['source'] = source == sourceManual
        ? sourceManual
        : source == sourceChaoxing ||
                (out['id'] ?? '').toString().startsWith('chaoxing|')
            ? sourceChaoxing
            : sourceServer;
    if ((out['id'] ?? '').toString().isEmpty) {
      out['id'] = out['source'] == sourceManual ? _manualId() : _serverId(out);
    }
    return out;
  }

  /// 保存教务同步结果：**保留已有手动项，整体替换教务项**。
  ///
  /// 登录同步传入账号归属，网络空响应不覆盖缓存。保留本地显式清理教务项的行为。
  static Future<void> saveExams(
    List<Map<String, dynamic>> serverExams, {
    String? semester,
    String? expectedOwner,
  }) =>
      _write(() async {
        final existing = await loadExams();
        final prefs = await SharedPreferences.getInstance();
        if (expectedOwner != null &&
            expectedOwner != StorageService.accountKey(prefs)) {
          return;
        }
        if (serverExams.isEmpty &&
            (expectedOwner != null ||
                !existing.any((row) => row['source'] == sourceManual))) {
          return;
        }
        final incoming = serverExams
            .map(_normalize)
            .where((entry) => entry['source'] == sourceServer);
        final server = {for (final entry in incoming) entry['id']: entry};
        if (serverExams.isNotEmpty && server.isEmpty) return;
        _keepEdits(existing, server);
        final other =
            existing.where((entry) => entry['source'] != sourceServer);
        await _store([...other, ...server.values],
            semester: semester, academic: true, expectedOwner: expectedOwner);
      });

  /// 添加一场手动考试（持久化，教务同步不会覆盖）。
  static Future<List<Map<String, dynamic>>> addManualExam(
    Map<String, dynamic> exam,
  ) =>
      _write(() async {
        final list = await loadExams();
        final entry = _normalize(Map<String, dynamic>.from(exam));
        entry['source'] = sourceManual;
        entry['id'] = _manualId();
        list.add(entry);
        await _store(list);
        return list;
      });

  /// 按 id 删除一场考试（手动项 / 教务项均可）。
  static Future<List<Map<String, dynamic>>> removeExam(String id) =>
      _write(() async {
        final list = await loadExams()
          ..removeWhere((e) => (e['id'] ?? '').toString() == id);
        await _store(list);
        return list;
      });

  /// 撤销删除：把原来那条考试按原位置放回去（id 不变）。
  ///
  /// [index] 是删除前它在列表里的位置；越界或为空时追加到末尾。
  /// 同 id 已存在则不做任何事，避免连点「撤销」插入两份。
  static Future<List<Map<String, dynamic>>> restoreExam(
    Map<String, dynamic> exam, {
    int? index,
  }) =>
      _write(() async {
        final list = await loadExams();
        final entry = _normalize(Map<String, dynamic>.from(exam));
        final id = (entry['id'] ?? '').toString();
        if (id.isNotEmpty &&
            list.any((e) => (e['id'] ?? '').toString() == id)) {
          return list;
        }
        final at = index != null && index >= 0 && index <= list.length
            ? index
            : list.length;
        list.insert(at, entry);
        await _store(list);
        return list;
      });

  static String? _cachedExamsKey;
  static String? _cachedExamsRaw;
  static List<Map<String, dynamic>>? _cachedExams;

  static List<Map<String, dynamic>> _cloneExamRows(
          List<Map<String, dynamic>> rows) =>
      [
        for (final row in rows)
          Map<String, dynamic>.of(row)
            ..updateAll((k, v) =>
                v is Map ? Map<String, dynamic>.from(v) : v),
      ];

  /// 读取缓存的考试列表（旧数据规范化补齐来源与 id）。
  static Future<List<Map<String, dynamic>>> loadExams() async {
    final prefs = await SharedPreferences.getInstance();
    await StorageService.preserveLocalExams(prefs);
    final key = _key(prefs, _kExams);
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) {
      if (_cachedExamsKey == key) {
        _cachedExamsRaw = null;
        _cachedExams = null;
      }
      return [];
    }
    if (_cachedExamsKey == key &&
        identical(raw, _cachedExamsRaw) &&
        _cachedExams != null) {
      return _cloneExamRows(_cachedExams!);
    }
    try {
      final list = jsonDecode(raw) as List;
      final seen = <String>{};
      final parsed = list
          .whereType<Map>()
          .map((entry) => _normalize(entry.cast<String, dynamic>()))
          .where((entry) => seen.add(jsonEncode(entry)))
          .toList();
      _cachedExamsKey = key;
      _cachedExamsRaw = raw;
      _cachedExams = _cloneExamRows(parsed);
      return parsed;
    } catch (_) {
      return [];
    }
  }

  /// 读取缓存学期
  static Future<String?> loadSemester() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_key(prefs, _kSemester));
  }

  /// 读取缓存更新时间（用于提示「上次更新于…」）
  static Future<DateTime?> loadUpdatedAt() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(prefs, _kUpdatedAt));
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  /// 找出「从今天起最近的一场考试」，没有则返回 null。
  /// 依赖考试项的 date 字段（格式如 2026-06-15）。
  static Future<ExamCountdown?> nextExam() async =>
      (await upcomingExamDays()).firstOrNull;

  static Future<List<ExamCountdown>> upcomingExamDays() async =>
      upcoming(await loadExams(), DateTime.now());

  static List<ExamCountdown> upcoming(
    List<Map<String, dynamic>> rows,
    DateTime now, {
    DateTime? selected,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final day = selected ?? today;
    final anchor = DateTime(day.year, day.month, day.day);
    final exams = <ExamCountdown>[];
    for (final row in rows) {
      final date = parseDate(row['date']?.toString());
      if (date == null) continue;
      final start = row['start_time']?.toString().trim() ?? '';
      final end = row['end_time']?.toString().trim() ?? '';
      final startsAt = _time(date, start);
      final endDate = parseDate(row['end_date']?.toString()) ?? date;
      final endsAt = endDate.isBefore(date) ? null : _time(endDate, end);
      final validEnd =
          endsAt != null && (startsAt == null || endsAt.isAfter(startsAt))
              ? endsAt
              : null;
      if (validEnd != null && !validEnd.isAfter(now)) continue;
      final active =
          startsAt != null && !startsAt.isAfter(now) && validEnd != null;
      final visibleDay = active && date.isBefore(today) ? today : date;
      if (visibleDay.isBefore(today) || visibleDay.isBefore(anchor)) continue;
      final name = row['name']?.toString().trim() ?? '';
      exams.add(ExamCountdown(
        name: name.isEmpty ? '未命名考试' : name,
        date: date,
        daysLeft:
            DateTime.utc(visibleDay.year, visibleDay.month, visibleDay.day)
                .difference(DateTime.utc(anchor.year, anchor.month, anchor.day))
                .inDays,
        classroom: row['classroom']?.toString().trim() ?? '',
        startTime: start,
        startsAt: startsAt,
        endsAt: validEnd,
      ));
    }
    return exams
      ..sort((first, second) {
        final byDay = first.daysLeft.compareTo(second.daysLeft);
        if (byDay != 0) return byDay;
        final order = first.rank(now).compareTo(second.rank(now));
        if (order != 0) return order;
        return (first.startsAt ?? first.date)
            .compareTo(second.startsAt ?? second.date);
      });
  }

  static DateTime? _time(DateTime day, String text) {
    final match = RegExp(r'^(\d{1,2})[:：](\d{2})').firstMatch(text);
    if (match == null) return null;
    final hour = int.parse(match[1]!);
    final minute = int.parse(match[2]!);
    if (hour > 23 || minute > 59) return null;
    return DateTime(day.year, day.month, day.day, hour, minute);
  }

  static DateTime? parseDate(String? raw) {
    final s = (raw ?? '').trim();
    if (s.isEmpty) return null;
    // 支持 2026-06-15 / 2026/06/15 / 2026年6月15日
    final m = RegExp(r'(\d{4})\D+(\d{1,2})\D+(\d{1,2})').firstMatch(s);
    if (m == null) return null;
    try {
      final month = int.parse(m.group(2)!);
      final day = int.parse(m.group(3)!);
      final date = DateTime(int.parse(m.group(1)!), month, day);
      return date.month == month && date.day == day ? date : null;
    } catch (_) {
      return null;
    }
  }
}

/// 最近考试倒计时数据
class ExamCountdown {
  final String name;
  final DateTime date;
  final int daysLeft; // 0=今天，1=明天...
  final String classroom;
  final String startTime;
  final DateTime? startsAt;
  final DateTime? endsAt;

  int rank(DateTime now) {
    if (startsAt == null) return 3;
    if (startsAt!.isAfter(now)) return 1;
    return endsAt == null ? 2 : 0;
  }

  const ExamCountdown({
    required this.name,
    required this.date,
    required this.daysLeft,
    this.classroom = '',
    this.startTime = '',
    this.startsAt,
    this.endsAt,
  });
}
