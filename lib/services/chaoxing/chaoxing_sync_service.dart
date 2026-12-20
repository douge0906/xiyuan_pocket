import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart' show DateUtils;
import 'package:pointycastle/digests/sha256.dart';

import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:flutter_chaoxing/flutter_chaoxing.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/todo.dart';
import '../../repositories/todo_repository.dart';
import '../exam_storage.dart';
import '../widget_sync_service.dart';

part 'learning_plan.dart';

/// ## 边界（用户 2026-11-23 明确划定）
/// 「最多其具备同步功能影响外界，其余为其独立服务项功能。」
///
/// 也就是说：
/// - **允许**：把学习通的作业写进「待办」、把考试写进「考试安排」——
///   这是「同步」这个动作本身该有的效果。
/// - **不允许**：往课表、成绩、一卡通、消息中心里塞任何东西；不注册全局
///   定时任务；不改别人的存储键。登录、拉取、解析、凭证保管全部留在本服务内。
///
/// ## 凭证与会话
/// 账号、密码都**不进 SharedPreferences**：会话（cookie + puid）与设备
/// uniqueId 存在系统安全存储（Android Keystore）。账号明文只用于界面回显。
///
/// `uniqueId` 由 [ChaoxingSignCrypto.newUniqueId] 生成一次后**永久复用**——
/// 每次登录换一个新设备号，学习通会判成新设备并索要短信二次验证。
///
class ChaoxingSyncService {
  ChaoxingSyncService._();

  // ───────────────── 存储键 ─────────────────

  /// 会话（cookie + puid/uid/fid）—— 安全存储。
  static const String _kSession = 'chaoxing_session_v1';

  /// 访问超星网页时用的 UA。用普通手机浏览器 UA —— 学习通的服务端对
  /// `passport2-api` 拒官方 App UA、对 `mobilelearn` 又只认官方 UA，
  /// 而我们要走的 `mooc1-api` 这两条都不沾，浏览器 UA 最稳。
  static const String _kUserAgent =
      'Mozilla/5.0 (Linux; Android 13; SM-G991B) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  /// 设备唯一号 —— 安全存储。见 [uniqueId] 注释。
  static const String _kUniqueId = 'chaoxing_unique_id_v1';

  /// 账号明文（仅用于设置页回显「已绑定 xxx」）。密码**永不落盘**。
  static const String _kAccount = 'chaoxing_account_v1';

  /// 同步开关。关掉只是不再自动同步，已写入的待办/考试不动。
  static const String _kEnabled = 'chaoxing_sync_enabled_v1';

  /// 上次同步时间（ISO8601）。
  static const String _kLastSync = 'chaoxing_last_sync_v1';

  /// 上次同步的结果摘要（给设置页显示一句话）。
  static const String _kLastSummary = 'chaoxing_last_summary_v1';

  /// 用户主动删除过的学习通待办，键与同步层同一套（见 [_idOn]）。
  static const String _kSuppressed = 'chaoxing_todo_suppressed_v1';

  /// 最近一次抓到的作业 / 考试列表（JSON 数组）。
  ///
  /// 存它们的唯一理由是**让页面秒开**：进页面先用它渲染，同步完成再覆盖。
  /// 不存的话每次进页面都是空白 + 转圈，而这份数据一小时前和现在几乎没差别。
  static const String _kWorks = 'chaoxing_works_v1';
  static const String _kExamsCache = 'chaoxing_exams_cache_v1';

  static const FlutterSecureStorage _secure = FlutterSecureStorage();

  /// 待办 id 前缀。`home_page` 的删除流程据此决定要不要登记抑制键。
  static const String todoIdPrefix = 'chaoxing_';

  static const String examIdPrefix = 'chaoxing|';

  // ───────────────── 串行锁 ─────────────────

  static final revision = ValueNotifier<int>(0);
  static final progress = ValueNotifier<({int done, int total})?>(null);
  static const _snapshot = 'chaoxing_lists_v2';
  static DateTime? _lastAttempt;
  static Future<ChaoxingSyncResult>? _sync;

  static Future<void> _lock = Future<void>.value();

  static Future<T> _exclusive<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    final prev = _lock;
    _lock = prev.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  // ───────────────── 抑制集合（用户删掉的别再回来） ─────────────────

  // 🔴 必须是 final 不是 const：const 集合不可变，`add`/`clear` 会抛
  //    `Unsupported operation: Cannot change an unmodifiable set`，
  //    后果是「用户删掉的待办下次同步又回来」（抑制键根本没登记上）。
  static final Set<String> _suppressed = <String>{};

  static Future<void> _loadSuppressed() async {
    if (_suppressed.isNotEmpty) return;
    try {
      final sp = await SharedPreferences.getInstance();
      _suppressed
        ..clear()
        ..addAll(sp.getStringList(_kSuppressed) ?? const <String>[]);
    } catch (_) {
      // 读不到就当空集：本次会话可能重建一条已删的待办，不阻断同步。
    }
  }

  static Future<void> _saveSuppressed() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setStringList(_kSuppressed, _suppressed.toList()..sort());
    } catch (_) {
      // 存不下只留内存态。
    }
  }

  /// 待办 id + 日期 的复合键（与本服务写待办时用的是同一套）。
  static String _idOn(String id, DateTime day) {
    final m = day.month.toString().padLeft(2, '0');
    final d = day.day.toString().padLeft(2, '0');
    return '$id@${day.year}$m$d';
  }

  /// 判断这条学习通待办是否被用户主动删过。
  static Future<bool> isSuppressed(String id, DateTime day) async {
    await _loadSuppressed();
    return _suppressed.contains(_idOn(id, day));
  }

  /// 登记「用户删掉了这条学习通待办」，并顺带清理过期键。
  static Future<void> suppress(String id, DateTime day) async {
    await _loadSuppressed();
    _suppressed.add(_idOn(id, day));
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _suppressed.removeWhere((k) {
      final at = k.indexOf('@');
      if (at < 0) return true;
      final raw = k.substring(at + 1);
      if (raw.length != 8) return true;
      final y = int.tryParse(raw.substring(0, 4));
      final m = int.tryParse(raw.substring(4, 6));
      final d = int.tryParse(raw.substring(6, 8));
      if (y == null || m == null || d == null) return true;
      return DateTime(y, m, d).isBefore(today);
    });
    await _saveSuppressed();
  }

  /// 解除抑制（用户撤销删除，或重新手动添加了同一天的同一条）。
  static Future<void> unsuppress(String id, DateTime day) async {
    await _loadSuppressed();
    if (_suppressed.remove(_idOn(id, day))) await _saveSuppressed();
  }

  /// 仅供测试。
  @visibleForTesting
  static void debugResetCaches() {
    _suppressed.clear();
    _lastAttempt = null;
    _preparedOwner = null;
  }

  static String? _preparedOwner;

  static Future<void> prepareLocal() async {
    final prefs = await SharedPreferences.getInstance();
    final owner = LearningPlan._owner(prefs);
    if (_preparedOwner == owner) return;
    await LearningPlan._serialize(() async {
      if (_preparedOwner == owner || owner != LearningPlan._owner(prefs)) {
        return;
      }
      final rows = await _rawRows('work', _kWorks);
      if (rows.isNotEmpty) {
        await LearningPlan._project(owner, rows,
            (prefs.getStringList(LearningPlan._deleted) ?? <String>[]).toSet());
        revision.value++;
      }
      _preparedOwner = owner;
    });
  }

  // ───────────────── 状态读取 ─────────────────

  /// 已绑定的账号明文（未绑定返回空串）。
  static Future<String> account() async {
    try {
      final sp = await SharedPreferences.getInstance();
      return (sp.getString(_kAccount) ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  /// 是否已绑定（有账号且有可用会话）。
  static Future<bool> isBound() async {
    final acc = await account();
    if (acc.isEmpty) return false;
    final s = await _loadSession();
    return s != null && s.isValid;
  }

  /// 自动同步开关，默认开（用户绑定的目的就是要它同步）。
  static Future<bool> enabled() async {
    try {
      final sp = await SharedPreferences.getInstance();
      return sp.getBool(_kEnabled) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> setEnabled(bool value) async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setBool(_kEnabled, value);
    } catch (_) {}
  }

  static Future<DateTime?> lastSyncAt() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_kLastSync);
      if (raw == null || raw.isEmpty) return null;
      return DateTime.tryParse(raw);
    } catch (_) {
      return null;
    }
  }

  static Future<String> lastSummary() async {
    try {
      final sp = await SharedPreferences.getInstance();
      return (sp.getString(_kLastSummary) ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  static Future<void> _recordSync(String summary) async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_kLastSync, DateTime.now().toIso8601String());
      await sp.setString(_kLastSummary, summary);
    } catch (_) {}
  }

  // ───────────────── 会话与设备号 ─────────────────

  /// 设备唯一号：生成一次后**永久复用**。
  ///
  /// 每次登录换一个新的，学习通会当成新设备并触发短信二次验证；
  /// 反过来，同一个号一直用，服务端才会认为「还是这台手机」。
  static Future<String> uniqueId() async {
    try {
      final existing = await _secure.read(key: _kUniqueId);
      if (existing != null && existing.trim().isNotEmpty) return existing;
      final fresh = ChaoxingSignCrypto.newUniqueId();
      await _secure.write(key: _kUniqueId, value: fresh);
      return fresh;
    } catch (_) {
      // 安全存储不可用（极少数机型）：退回进程内临时号，本次会话仍能登录。
      return ChaoxingSignCrypto.newUniqueId();
    }
  }

  static Future<ChaoxingSession?> _loadSession() async {
    try {
      final raw = await _secure.read(key: _kSession);
      if (raw == null || raw.isEmpty) return null;
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      final s = ChaoxingSession.fromJson(map.cast<String, dynamic>());
      return s.isValid ? s : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _saveSession(ChaoxingSession s) async {
    await _secure.write(key: _kSession, value: jsonEncode(s.toJson()));
  }

  // ───────────────── 绑定 / 解绑 ─────────────────

  /// 绑定账密并立即同步一次。
  ///
  /// 返回值里的 [ChaoxingBindResult.message] 已经是可以直接展示给用户的中文。
  static Future<ChaoxingBindResult> bind(
      String account, String password) async {
    final acc = account.trim();
    if (acc.isEmpty) {
      return const ChaoxingBindResult(false, '请输入学习通账号（手机号）');
    }
    if (password.isEmpty) {
      return const ChaoxingBindResult(false, '请输入学习通密码');
    }

    final existing = await uniqueId();
    final auth = ChaoxingAuthService();
    ChaoxingSession session;
    try {
      session = await auth.login(
        ChaoxingCredentials(account: acc, password: password),
      );
      // 登录成功后把设备号挂回会话，后续请求头才带得上。
      session = session.copyWith(clientId: existing);
    } on ChaoxingCaptchaRequired {
      return const ChaoxingBindResult(
        false,
        '学习通要求人机验证。请先用手机 App 或浏览器登录一次学习通，'
        '完成验证后再回来绑定。',
      );
    } on ChaoxingSecondaryVerificationRequired {
      return const ChaoxingBindResult(
        false,
        '学习通认为这是一台新设备，需要短信二次验证。'
        '请先用手机 App 登录一次学习通，再回来绑定。',
      );
    } on ChaoxingBadCredentials {
      return const ChaoxingBindResult(false, '账号或密码不对，学习通没有通过');
    } catch (e) {
      return ChaoxingBindResult(false, '登录失败：${_friendly(e)}');
    }

    try {
      await _saveSession(session);
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_kAccount, acc);
      await sp.setBool(_kEnabled, true);
    } catch (e) {
      return ChaoxingBindResult(false, '登录成功但保存凭证失败：${_friendly(e)}');
    }

    final r = await syncNow();
    if (r.error != null) {
      return ChaoxingBindResult(true, '已绑定，但首次同步没成功：${r.error}');
    }
    return ChaoxingBindResult(true, '已绑定：${r.summary}');
  }

  /// 解绑：清掉会话、账号、设备号与抑制集合。
  ///
  /// 已写进待办/考试的内容**不删** —— 那是用户自己的数据，解绑不该顺手清掉
  /// 他的待办列表。用户想清可以逐条删。
  static Future<void> unbind() => _exclusive(() async {
        try {
          await _secure.delete(key: _kSession);
          await _secure.delete(key: _kUniqueId);
          final sp = await SharedPreferences.getInstance();
          await sp.remove(_kAccount);
          await sp.remove(_snapshot);
          await sp.remove(_kWorks);
          await sp.remove(_kExamsCache);
          _lastAttempt = null;
          _preparedOwner = null;
          revision.value++;
          await sp.remove(_kLastSync);
          await sp.remove(_kLastSummary);
          await sp.setBool(_kEnabled, false);
          _suppressed.clear();
          await sp.remove(_kSuppressed);
        } catch (_) {}
      });

  // ───────────────── 同步 ─────────────────

  /// 立即同步一次（设置页按钮 / 绑定后自动调）。
  static Future<ChaoxingSyncResult> syncNow() => _sync ??= _exclusive(() async {
        _lastAttempt = DateTime.now();
        try {
          return await _syncInner();
        } catch (_) {
          return const ChaoxingSyncResult(error: '本地同步未完成，请稍后重试');
        }
      }).whenComplete(() {
        progress.value = null;
        _sync = null;
      });

  /// 到点才同步：距上次同步超过 [minInterval] 才真的跑。
  ///
  /// 由课表/首页这类「用户本来就会打开的页面」顺手触发，不注册任何后台任务。
  /// 最近一次同步抓到的**作业**（不只是进待办的那些）。
  ///
  /// 页面要展示全貌：待做的排前面，交完的、过期的也要能看到，否则用户
  /// 会以为「我明明交过这次的作业，怎么列表里没有」。
  static Future<List<CxTaskRow>> works() => _rows('work', _kWorks);
  static Future<List<CxTaskRow>> exams() => _rows('exam', _kExamsCache);

  static Future<List<CxTaskRow>> _rows(String kind, String legacyKey) async {
    final prefs = await SharedPreferences.getInstance();
    final owner = LearningPlan._owner(prefs);
    final removed =
        (prefs.getStringList(LearningPlan._deleted) ?? <String>[]).toSet();
    final rows = await _rawRows(kind, legacyKey);
    final todos = <String, Todo>{
      if (kind == 'work')
        for (final task in await TodoRepository.instance.getAll())
          if (task.isLearningWork) task.id: task,
    };
    return [
      for (final row in rows)
        if (!LearningPlan._removed(removed, owner, row))
          row.withLocal(owner, todos[LearningPlan.workId(owner, row.id)]),
    ];
  }

  static String? _cachedSnapshotRaw;
  static Map<String, dynamic>? _cachedSnapshotMap;

  static Future<List<CxTaskRow>> _rawRows(String kind, String legacyKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final snapshot = prefs.getString(_snapshot);
      Map<String, dynamic>? cache;
      if (snapshot != null) {
        if (identical(snapshot, _cachedSnapshotRaw) &&
            _cachedSnapshotMap != null) {
          cache = _cachedSnapshotMap;
        } else {
          final parsed = jsonDecode(snapshot);
          if (parsed is Map<String, dynamic>) {
            _cachedSnapshotRaw = snapshot;
            _cachedSnapshotMap = parsed;
            cache = parsed;
          }
        }
      }
      if (cache != null &&
          cache['owner'] != null &&
          cache['owner'] != LearningPlan._owner(prefs)) {
        return const [];
      }
      final decoded = cache == null
          ? jsonDecode(prefs.getString(legacyKey) ?? '[]')
          : cache[kind];
      if (decoded is! List) return const [];
      final out = <CxTaskRow>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        out.add(CxTaskRow.fromJson(item.cast<String, dynamic>()));
      }
      return out;
    } catch (_) {
      // 缓存坏了就当没有 —— 它只负责秒开，不是真相来源。
      return const [];
    }
  }

  static CxTaskRow _toRow(ChaoxingTaskItem t) => CxTaskRow(
        id: LearningTasks.identity(t),
        titleKey: LearningTasks.titleKey(t),
        title: t.title,
        courseName: t.courseName,
        type: t.type,
        status: t.isPending &&
                t.endTime.millisecondsSinceEpoch > 0 &&
                !t.endTime.isAfter(DateTime.now())
            ? cxOverdue
            : t.status,
        deadline: t.type == 'exam' && t.openTime.millisecondsSinceEpoch > 0
            ? t.openTime
            : t.type == 'work' && t.endTime.millisecondsSinceEpoch > 0
                ? t.endTime
                : null,
      );

  static Future<ChaoxingSyncResult?> syncIfDue({
    Duration minInterval = const Duration(minutes: 30),
  }) async {
    try {
      await prepareLocal();
    } catch (_) {
      return const ChaoxingSyncResult(error: '本地同步未完成，请稍后重试');
    }
    if (_sync != null || !await enabled()) return null;
    if (_lastAttempt != null &&
        DateTime.now().difference(_lastAttempt!) <
            const Duration(minutes: 10)) {
      return null;
    }
    if (!await isBound()) return null;
    final last = await lastSyncAt();
    if (last != null && DateTime.now().difference(last) < minInterval) {
      return null;
    }
    return syncNow();
  }

  static Future<ChaoxingSyncResult> _syncInner() async {
    final owner = LearningPlan._owner(await SharedPreferences.getInstance());
    final session = await _loadSession();
    if (session == null) {
      return const ChaoxingSyncResult(error: '还没有绑定学习通，或会话已失效');
    }

    final api = ChaoxingApiService();
    TaskBatch batch;
    try {
      progress.value = (done: 0, total: 0);
      final groups = await _fetchCourses(session);
      if (groups.isEmpty) {
        return const ChaoxingSyncResult(error: '未读取到课程，请检查学习通绑定状态');
      }
      batch = await LearningTasks.collect(
        groups,
        (group, type) => type == 'work'
            ? api.fetchWorkList(session,
                courseId: group.courseId, classId: group.classId)
            : api.fetchExamList(session,
                courseId: group.courseId, classId: group.classId),
        progress: (done, total) => progress.value = (done: done, total: total),
      );
      if (batch.items.isEmpty &&
          ((await works()).isNotEmpty || (await exams()).isNotEmpty)) {
        return const ChaoxingSyncResult(error: '本次列表为空，已保留原有作业和考试');
      }
    } on FormatException {
      return const ChaoxingSyncResult(error: '无法识别学习通列表，已保留上次结果');
    } catch (error) {
      return ChaoxingSyncResult(error: _friendly(error));
    }
    return applyBatch(batch, expectedOwner: owner);
  }

  static List<ChaoxingTaskItem> _matchPrevious(
    List<ChaoxingTaskItem> tasks,
    Iterable<CxTaskRow> previous,
  ) {
    final oldIds = <(String, String), Set<String>>{};
    for (final row in previous) {
      if (row.titleKey.isEmpty || row.id.isEmpty) continue;
      (oldIds[(row.type, row.titleKey)] ??= {}).add(row.id);
    }
    final counts = <(String, String), int>{};
    for (final task in tasks) {
      final key = (task.type, LearningTasks.titleKey(task));
      counts[key] = (counts[key] ?? 0) + 1;
    }
    return tasks.map((task) {
      final titleKey = LearningTasks.titleKey(task);
      final key = (task.type, titleKey);
      final matches = oldIds[key];
      if (counts[key] != 1 || matches == null || matches.length != 1) {
        return task;
      }
      final old = matches.single;
      if (old == task.id || (old != titleKey && task.id != titleKey)) {
        return task;
      }
      return LearningTasks.withId(task, old);
    }).toList();
  }

  static Future<void> _saveRows(SharedPreferences prefs, String owner,
      Iterable<CxTaskRow> works, Iterable<CxTaskRow> exams) async {
    final snapshot = {
      'owner': owner,
      'work': works.map((row) => row.toJson()).toList(),
      'exam': exams.map((row) => row.toJson()).toList(),
    };
    if (!await prefs.setString(_snapshot, jsonEncode(snapshot))) {
      throw StateError('任务列表保存失败');
    }
    await prefs.remove(_kWorks);
    await prefs.remove(_kExamsCache);
  }

  @visibleForTesting
  static Future<ChaoxingSyncResult> applyBatch(TaskBatch batch,
          {String? expectedOwner}) =>
      LearningPlan._serialize(() async {
        final prefs = await SharedPreferences.getInstance();
        final owner = LearningPlan._owner(prefs);
        if (expectedOwner != null && expectedOwner != owner) {
          return const ChaoxingSyncResult(error: '账号已变化，请重新同步');
        }
        final oldWorks = await _rawRows('work', _kWorks);
        final oldExams = await _rawRows('exam', _kExamsCache);
        final items = _matchPrevious(batch.items, [...oldWorks, ...oldExams]);
        final deleted =
            (prefs.getStringList(LearningPlan._deleted) ?? <String>[]).toSet();
        bool visible(CxTaskRow row) =>
            !LearningPlan._removed(deleted, owner, row);
        List<CxTaskRow> cache(String type, List<CxTaskRow> previous) {
          final rows = <String, CxTaskRow>{
            for (final row in previous)
              if (batch.partial || row.isTodo) row.id: row,
          };
          for (final task in items.where((task) => task.type == type)) {
            final row = _toRow(task);
            if (row.status == LearningTasks.unknown &&
                rows.containsKey(row.id)) {
              continue;
            }
            rows[row.id] = row;
          }
          return rows.values.toList();
        }

        final workRows = cache('work', oldWorks);
        final examRows = cache('exam', oldExams);
        final todos = await LearningPlan._project(owner, workRows, deleted);
        final exams = await _writeExams(
            items
                .where((task) => task.type == 'exam' && visible(_toRow(task)))
                .toList(),
            owner);
        await _saveRows(
            prefs, owner, workRows.where(visible), examRows.where(visible));
        _preparedOwner = owner;
        final message = _summaryOf(todos, exams);
        final summary = batch.partial ? '部分任务未取到，已保留旧记录。$message' : message;
        if (batch.partial) {
          await prefs.setString(_kLastSummary, summary);
        } else {
          await _recordSync(summary);
        }
        revision.value++;
        return ChaoxingSyncResult(
          addedTodos: todos.added,
          removedTodos: todos.removed,
          exams: exams.written,
          summary: summary,
        );
      });

  /// 课程列表。`backclazzdata` 是 JSON，结构是「班级 → 课程」：
  /// `channelList[i].content` 是一个班级（`id`=classId、`name`=班级名），
  /// 课程在 `content.course.data[]`（`id`=courseId、`name`=课程名）。
  static Future<List<CourseGroup>> _fetchCourses(
    ChaoxingSession session,
  ) async {
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      followRedirects: false,
      validateStatus: (s) => s != null && s < 500,
    ));
    final res = await dio.get<String>(
      'https://mooc1-api.chaoxing.com/mycourse/backclazzdata',
      queryParameters: <String, String>{
        'view': 'json',
        'getTchClazzType': '1',
        'mcode': '',
      },
      options: Options(
        responseType: ResponseType.plain,
        headers: <String, String>{
          'User-Agent': _kUserAgent,
          'Accept': 'application/json, text/plain, */*',
          'Cookie': session.cookieHeader,
        },
      ),
    );
    final body = res.data ?? '';
    if (body.trim().isEmpty) return const [];
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return const [];
    }
    if (decoded is! Map) return const [];
    final list = decoded['channelList'];
    if (list is! List) return const [];

    final out = <CourseGroup>[];
    for (final ch in list) {
      if (ch is! Map) continue;
      final content = ch['content'];
      if (content is! Map) continue;
      final classId = (content['id'] ?? '').toString();
      final className = (content['name'] ?? '').toString();
      final course = content['course'];
      if (course is! Map) continue;
      final data = course['data'];
      if (data is! List) continue;
      for (final row in data) {
        if (row is! Map) continue;
        final courseId = (row['id'] ?? '').toString();
        final name = (row['name'] ?? '').toString().trim();
        if (courseId.isEmpty || classId.isEmpty) continue;
        out.add((
          courseId: courseId,
          classId: classId,
          courseName: name.isEmpty ? className : name,
        ));
      }
    }
    return out;
  }

  static const cxTodo = LearningTasks.pending;
  static const cxSubmitted = LearningTasks.submitted;
  static const cxGraded = LearningTasks.graded;
  static const cxOverdue = LearningTasks.overdue;

  static Future<({int written, int skipped})> _writeExams(
    List<ChaoxingTaskItem> items,
    String owner,
  ) async {
    final fresh = <Map<String, dynamic>>[];
    final retired = <String>{};
    var skipped = 0;
    for (final t in items) {
      if (t.type != 'exam') continue;
      if (t.title.trim().isEmpty) continue;
      final key = LearningTasks.identity(t);
      final id = LearningPlan.examId(owner, key);
      if (t.status >= cxTodo) retired.add('$examIdPrefix$key');
      if ((t.status > cxTodo && t.status <= LearningTasks.finished) ||
          (t.endTime.millisecondsSinceEpoch > 0 &&
              !t.endTime.isAfter(DateTime.now()))) {
        retired.add(id);
        continue;
      }
      if (!t.isPending) continue;
      final start = t.openTime;
      if (start.millisecondsSinceEpoch <= 0) {
        // 没有日期就没法进「考试安排」——排在一张空日期卡上比没有更糟。
        // 计数带出去，让摘要如实说「N 场没解析出日期」。
        skipped++;
        continue;
      }

      String two(int n) => n.toString().padLeft(2, '0');
      final date = '${start.year}-${two(start.month)}-${two(start.day)}';
      fresh.add(<String, dynamic>{
        'id': id,
        'name': t.title.trim(),
        'date': date,
        'start_time': '${two(start.hour)}:${two(start.minute)}',
        'end_time':
            t.endTime.millisecondsSinceEpoch > 0 && t.endTime.isAfter(start)
                ? '${two(t.endTime.hour)}:${two(t.endTime.minute)}'
                : '',
        if (t.endTime.isAfter(start) &&
            (start.day != t.endTime.day ||
                start.month != t.endTime.month ||
                start.year != t.endTime.year))
          'end_date':
              '${t.endTime.year}-${two(t.endTime.month)}-${two(t.endTime.day)}',
        // 学习通不提供考场与监考老师，留空；考试页对空值本来就有兜底。
        'classroom': '',
        'teacher': '',
        'source': ExamStorage.sourceChaoxing,
      });
    }

    await ExamStorage.mergeChaoxing(fresh, retired: retired);
    if (fresh.isNotEmpty || retired.isNotEmpty) {
      await WidgetSyncService.syncExamWidget();
    }
    return (written: fresh.length, skipped: skipped);
  }

  static String _summaryOf(
    ({int added, int removed}) todos,
    ({int written, int skipped}) exams,
  ) {
    final added = todos.added;
    final removed = todos.removed;
    final parts = <String>[
      if (added > 0) '新增 $added 条待办',
      if (exams.written > 0) '同步 ${exams.written} 场考试',
      if (removed > 0) '清理 $removed 条已结束',
      if (exams.skipped > 0) '${exams.skipped} 场考试缺少开考时间',
    ];
    return parts.isEmpty ? '没有新的作业或考试' : parts.join('，');
  }

  /// 把底层异常翻成一句用户能看懂的话。
  static String _friendly(Object e) {
    final s = e.toString().replaceFirst('Exception: ', '').trim();
    if (s.isEmpty) return '网络异常，请稍后重试';
    if (s.contains('Timeout') || s.contains('timed out')) return '网络超时';
    if (s.contains('SocketException') || s.contains('ClientException')) {
      return '连不上学习通，请检查网络';
    }
    if (s.contains('Unexpected response') ||
        s.contains('unexpected response') ||
        s.contains('非预期')) {
      return '学习通返回了看不懂的内容（可能在做维护）';
    }
    return s.length > 40 ? '${s.substring(0, 40)}…' : s;
  }
}

/// [ChaoxingSyncService.bind] 的结果。
/// 课程列表里的一条（课程 + 班级）。同步只需要这三个字段。
/// 页面上要展示的一条作业/考试（同步后落盘、进页面先读它）。
///
/// 与 [ChaoxingTaskItem] 的区别：那个是**超星接口的形状**（一堆用不上的
/// 字段、状态还是原始枚举），这个是**界面真正需要的五样东西**，而且能
/// 直接 jsonEncode 存盘。两者刻意分开，接口改版时只需改映射函数。
class CxTaskRow {
  const CxTaskRow({
    required this.id,
    required this.title,
    required this.courseName,
    required this.type,
    required this.status,
    this.deadline,
    this.url = '',
    this.titleKey = '',
    this.todo,
    this.owner = '',
  });

  final String id;
  final String titleKey;
  final String title;
  final String courseName;

  /// `work` / `exam`。
  final String type;

  final int status;

  /// 截止（作业）或开考（考试）时间；解析不出来就是 null。
  final DateTime? deadline;

  /// 点进去在 WebView 里打开的地址。
  final String url;

  final Todo? todo;
  final String owner;
  CxTaskRow withLocal(String owner, Todo? todo) => CxTaskRow(
        id: id,
        titleKey: titleKey,
        title: title,
        type: type,
        courseName: courseName,
        status: status,
        deadline: deadline ?? todo?.dueAt,
        url: url,
        owner: owner,
        todo: todo,
      );
  bool get isExam => type == 'exam';
  bool get locallyDone =>
      todo?.completed == true && status == LearningTasks.pending;
  bool get isTodo =>
      status == ChaoxingSyncService.cxTodo && !locallyDone && !isOverdue;
  bool get isOverdue =>
      status == ChaoxingSyncService.cxOverdue ||
      (!isExam &&
          status == LearningTasks.pending &&
          !locallyDone &&
          deadline != null &&
          !deadline!.isAfter(DateTime.now()));
  bool get isGraded => status == ChaoxingSyncService.cxGraded;
  bool get isSubmitted =>
      status == ChaoxingSyncService.cxSubmitted ||
      status == LearningTasks.reviewing ||
      status == LearningTasks.finished;

  String get statusLabel {
    if (locallyDone) return '本机已完成';
    if (status == LearningTasks.reviewing) return '待批阅';
    if (status == LearningTasks.finished) return '已完成';
    if (status < 0 || status > ChaoxingSyncService.cxOverdue) {
      return '状态待确认';
    }
    if (isOverdue) return '已过期';
    if (isGraded) return '已批阅';
    if (isSubmitted) return '已提交';
    return isExam ? '待考试' : '未提交';
  }

  /// 排序键：待办的排最前，然后按截止时间从近到远。
  /// 没有截止时间的排最后（它们不知道该插在哪儿）。
  int get sortRank {
    if (isTodo) return 0;
    if (isOverdue) return 2;
    return 1;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'titleKey': titleKey,
        'title': title,
        'course_name': courseName,
        'type': type,
        'status': status,
        'deadline': deadline?.toIso8601String() ?? '',
        'url': url,
      };

  factory CxTaskRow.fromJson(Map<String, dynamic> j) {
    final raw = (j['deadline'] ?? '').toString();
    return CxTaskRow(
      id: (j['id'] ?? '').toString(),
      titleKey: (j['titleKey'] ?? '').toString(),
      title: (j['title'] ?? '').toString(),
      courseName: (j['course_name'] ?? '').toString(),
      type: (j['type'] ?? 'work').toString(),
      status: int.tryParse('${j['status']}') ?? LearningTasks.unknown,
      deadline: raw.isEmpty ? null : DateTime.tryParse(raw),
      url: (j['url'] ?? '').toString(),
    );
  }
}

class ChaoxingBindResult {
  const ChaoxingBindResult(this.ok, this.message);

  final bool ok;
  final String message;
}

/// [ChaoxingSyncService.syncNow] 的结果。
class ChaoxingSyncResult {
  const ChaoxingSyncResult({
    this.addedTodos = 0,
    this.removedTodos = 0,
    this.exams = 0,
    this.summary = '',
    this.error,
  });

  final int addedTodos;
  final int removedTodos;
  final int exams;
  final String summary;

  /// 非空表示这次同步失败，[summary] 无意义。
  final String? error;
}

typedef TaskBatch = ({List<ChaoxingTaskItem> items, bool partial});

typedef CourseGroup = ({String courseId, String classId, String courseName});
typedef ReadList = Future<List<ChaoxingCourseTask>> Function(
    CourseGroup group, String type);

class LearningTasks {
  static const pending = 0;
  static const submitted = 1;
  static const graded = 2;
  static const overdue = 3;
  static const reviewing = 4;
  static const finished = 5;
  static const unknown = -1;

  static int classify(ChaoxingCourseTask row) {
    final text = '${row.statusText} ${row.detail}';
    if (text.contains('待批阅')) return reviewing;
    if (RegExp('已完成|已交卷|已结束并提交').hasMatch(text)) return finished;
    if (RegExp('已批阅|已评分').hasMatch(text)) return graded;
    if (RegExp('已提交|已交(?!卷)').hasMatch(text)) return submitted;
    if (RegExp('已过期|已截止|已结束').hasMatch(text)) return overdue;
    if (RegExp('未提交|未交|未完成|待完成|未开始|待考|未考').hasMatch(text)) {
      return pending;
    }
    return switch (row.status) {
      1 => pending,
      2 => overdue,
      3 => reviewing,
      4 => graded,
      5 when row.isExam => pending,
      _ => RegExp('做作业|去考试').hasMatch(text) ? pending : unknown,
    };
  }

  static String identity(ChaoxingTaskItem task) {
    if (task.id.isNotEmpty) return task.id;
    return fallbackId(task.courseId, task.classId, task.title);
  }

  static String fallbackId(String course, String group, String title) =>
      'course_${course}_${group}_${Uri.encodeComponent(title.trim())}';

  static String titleKey(ChaoxingTaskItem task) =>
      fallbackId(task.courseId, task.classId, task.title);

  static ChaoxingTaskItem withId(ChaoxingTaskItem task, String id) =>
      ChaoxingTaskItem(
        id: id,
        type: task.type,
        courseId: task.courseId,
        classId: task.classId,
        courseName: task.courseName,
        title: task.title,
        status: task.status,
        openTime: task.openTime,
        endTime: task.endTime,
      );

  static ChaoxingTaskItem convert(CourseGroup group, ChaoxingCourseTask row,
      {DateTime? now}) {
    final status = classify(row);
    final text = {row.detail, row.statusText}.join(' ');
    final missing = DateTime.fromMillisecondsSinceEpoch(0);
    final reference = now ?? DateTime.now();
    DateTime? start;
    DateTime? end;
    if (status == pending) {
      final range = times(text, today: reference, exam: row.isExam);
      final remaining = RegExp(
              r'剩余\s*(?=\d+\s*(?:天|小时|分))(?:(\d+)\s*天)?\s*(?:(\d+)\s*小时)?\s*(?:(\d+)\s*分)?')
          .firstMatch(text);
      if (remaining != null) {
        final rounded = DateTime(reference.year, reference.month, reference.day,
            reference.hour, reference.minute);
        end = rounded.add(Duration(
          days: int.parse(remaining[1] ?? '0'),
          hours: int.parse(remaining[2] ?? '0'),
          minutes: int.parse(remaining[3] ?? '0'),
        ));
      }
      final interval = range.start != null &&
          range.end != null &&
          range.end!.isAfter(range.start!);
      if (row.isExam && (interval || RegExp('开考|开始时间|考试时间').hasMatch(text))) {
        start = range.start;
      }
      if (interval || RegExp('截止|结束时间|最晚提交').hasMatch(text)) {
        end = range.end ?? end;
      }
    }
    final query =
        Uri.tryParse(row.url)?.queryParameters ?? const <String, String>{};
    final remote = row.isExam
        ? query['examId'] ?? query['examid']
        : query['workId'] ?? query['workid'];
    return ChaoxingTaskItem(
      id: remote?.isNotEmpty == true
          ? 'remote_${group.courseId}_${group.classId}_$remote'
          : fallbackId(group.courseId, group.classId, row.title),
      title: row.title.trim(),
      courseName: group.courseName,
      courseId: group.courseId,
      classId: group.classId,
      type: row.type,
      status: status,
      openTime: start ?? missing,
      endTime: end ?? missing,
    );
  }

  static Future<TaskBatch> collect(Iterable<CourseGroup> groups, ReadList read,
      {void Function(int done, int total)? progress}) async {
    final unique = {
      for (final group in groups) (group.courseId, group.classId): group
    };
    final jobs = [
      for (final group in unique.values)
        for (final type in const ['work', 'exam']) (group, type),
    ];
    final results = <int, List<ChaoxingTaskItem>>{};
    var cursor = 0;
    var done = 0;
    Future<void> worker() async {
      while (cursor < jobs.length) {
        final index = cursor++;
        final (group, type) = jobs[index];
        try {
          final rows = await read(group, type);
          results[index] = [
            for (final row in rows)
              if (row.title.trim().isNotEmpty && row.type == type)
                convert(group, row),
          ];
        } catch (_) {
          results.remove(index);
        } finally {
          progress?.call(++done, jobs.length);
        }
      }
    }

    await Future.wait(List.generate(3, (_) => worker()));
    if (results.isEmpty) throw const FormatException('没有可读的作业或考试列表');
    final merged = <(String, String), ChaoxingTaskItem>{};
    var partial = results.length < jobs.length;
    for (var index = 0; index < jobs.length; index++) {
      for (final task in results[index] ?? const <ChaoxingTaskItem>[]) {
        if (task.status == unknown) partial = true;
        final key = (task.type, identity(task));
        final previous = merged[key];
        if (previous != null && previous.status != task.status) {
          partial = true;
          if (previous.status > pending || task.status == unknown) continue;
        }
        merged[key] = task;
      }
    }
    if (merged.isEmpty && partial) throw const FormatException('未能核对任务状态');
    return (items: merged.values.toList(), partial: partial);
  }

  static ({DateTime? start, DateTime? end}) times(String text,
      {DateTime? today, bool exam = false}) {
    final now = today ?? DateTime.now();
    final matches = RegExp(
            r'(?:^|[^\d])(?:(\d{4})\s*[-/年.]\s*)?(\d{1,2})\s*[-/月.]\s*(\d{1,2})'
            r'(?:\s*日)?(?:\s*(\d{1,2})[:：](\d{2}))?')
        .allMatches(text);
    final dates = <DateTime>[];
    var hasStartClock = false;
    var lastIndex = 0;
    for (final match in matches) {
      final month = int.parse(match[2]!);
      final day = int.parse(match[3]!);
      final hour = int.parse(match[4] ?? '23');
      final minute = int.parse(match[5] ?? '59');
      var year = int.tryParse(match[1] ?? '') ??
          (dates.isNotEmpty ? dates.first.year : now.year);
      if (match[1] == null) {
        final reference = dates.isNotEmpty ? dates.first : now;
        if (reference.month - month > 6) year++;
        if (dates.isEmpty && month - reference.month > 6) year--;
      }
      final date = DateTime(year, month, day, hour, minute);
      if (date.month != month ||
          date.day != day ||
          hour >= 24 ||
          minute >= 60) {
        continue;
      }
      if (dates.isEmpty) hasStartClock = match[4] != null;
      dates.add(date);
      lastIndex = match.end;
    }
    if (dates.isEmpty) return (start: null, end: null);
    final first = dates.first;
    if (dates.length == 1) {
      final clock = RegExp(r'^\s*[-~至—～]\s*(\d{1,2})[:：](\d{2})')
          .firstMatch(text.substring(lastIndex));
      if (clock != null) {
        final hour = int.parse(clock[1]!);
        final minute = int.parse(clock[2]!);
        final end = DateTime(first.year, first.month, first.day, hour, minute);
        if (hour < 24 && minute < 60 && end.isAfter(first)) dates.add(end);
      }
    }
    if (dates.length == 1) {
      if (RegExp('截止|结束时间|最晚提交').hasMatch(text)) {
        return (start: null, end: first);
      }
      if (exam || RegExp('开始时间|开放时间').hasMatch(text)) {
        return (start: hasStartClock ? first : null, end: null);
      }
    }
    return (start: !exam || hasStartClock ? first : null, end: dates.last);
  }
}
