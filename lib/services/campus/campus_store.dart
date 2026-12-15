import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'campus_session.dart';
import 'cas_client.dart';
import 'card_balance.dart';
import 'course_fetcher.dart';
import 'empty_classroom_fetcher.dart';
import 'jwgl_client.dart';
import 'study_client.dart';
import 'sygl_client.dart';
import 'web_campus_client.dart';
import 'web_campus_auth.dart';
import '../../models/study_models.dart';

/// 教务会话缓存（本地版：把「登录一次」的成果存下来，避免每次查询都过验证码）。
///
/// 说明：账密本身**不在这里存** —— 本地版的账号沿用「用户页」已绑定的
/// 统一认证账号（`StorageService.loadUserConfig()`），这里只缓存会话 cookie。
class CampusStore {
  static const FlutterSecureStorage _secure = FlutterSecureStorage();

  static const _snapshot = 'local_campus_session_v2';
  static const sessionTtl = Duration(minutes: 20);
  static Future<void> _writes = Future.value();

  // 所有者、时间和 cookie 在同一个安全存储条目里，避免切号中途读到混合数据。
  static Future<void> _write(Future<void> Function() action) {
    final next = _writes.then((_) => action());
    _writes = next.catchError((Object _) {});
    return next;
  }

  static Future<void> saveSession(
    Map<String, String> cookies, {
    required String username,
  }) =>
      _write(() => _secure.write(
          key: _snapshot,
          value: jsonEncode({
            'user': username,
            'at': DateTime.now().toIso8601String(),
            'cookies': cookies,
          })));

  static Future<Map<String, String>?> loadFreshSession({
    required String username,
  }) async {
    await _writes;
    final raw = await _secure.read(key: _snapshot);
    if (username.isEmpty || raw == null) return null;
    try {
      final data = jsonDecode(raw) as Map;
      if (data['user'] != username) return null;
      final at = DateTime.tryParse(data['at'].toString());
      if (at == null) return null;
      final age = DateTime.now().difference(at);
      if (age.isNegative || age >= sessionTtl) return null;
      return Map<String, String>.from(data['cookies'] as Map);
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearSession() async {
    await _write(() async {
      await _secure.delete(key: _snapshot);
      for (final key in const [
        'local_campus_session',
        'local_campus_session_at',
        'local_campus_session_user'
      ]) {
        await _secure.delete(key: key);
      }
    });
    EmptyClassroomFetcher.clearCache();
  }
}

/// 本地直连门面：对外只暴露「查成绩 / 查考试」。
///
/// 内部流程：**复用会话 → 命中失效则自动重登一次**（只有会话失效时才需要过验证码）。
/// 账密由调用方传入（来自「用户页」已绑定的账号），本类不负责保存账密。
class LocalCampusService {
  static CampusSession? _session;
  static String? _sessionUser;

  /// 融合门户会话 —— 与教务会话**互相独立**（两个子系统各自的 cookie）。
  /// 一卡通余额走这里；教务（成绩/考试/课表）走 [_session]。
  static CampusSession? _portalSession;
  static String? _portalUser;

  static final _web = WebCampusAuth();

  static void _guardWeb() {
    if (kIsWeb) {
      throw CampusException('网页版暂不支持该功能，请使用安卓 App');
    }
  }

  /// 教务登录进行中的 Future：启动时课表同步、补学生姓名等并发请求共享同一次登录。
  ///
  /// 没有这层合并时，两个请求会同时看到内存会话为空，各自 CAS 登录一次；后到的
  /// 请求会被 `CasClient` 的 8 秒本地节流拦下，表现为「刚打开 App 点查询就提示登录频繁」。
  static Future<CampusSession>? _loginInflight;
  static String? _loginInflightUser;

  /// 串行化会话获取与登录初始化，避免两个并发调用在缓存读取前后重复创建会话。
  static Future<void> _ensureGate = Future<void>.value();

  /// 上一次登录说明（成功尝试次数 / 失败原因），便于排查
  static String lastLoginNote = '';

  static int _generation = 0;

  static void clear() {
    _generation++;
    _session?.close();
    _session = null;
    _sessionUser = null;
    _loginInflight = null;
    _loginInflightUser = null;
    _portalSession?.close();
    _portalSession = null;
    _portalUser = null;
    if (kIsWeb) _web.clear();
    EmptyClassroomFetcher.clearCache();
  }

  static Future<WebLoginStart> beginWebLogin(
          String username, String password) =>
      _web.begin(username, password);

  static Future<void> submitWebCaptcha(String code) => _web.submit(code);

  static void cancelWebCaptcha() => _web.cancelPending();

  static Future<T> _ensureLocked<T>(Future<T> Function() action) async {
    final previous = _ensureGate;
    final completer = Completer<void>();
    _ensureGate = completer.future;
    await previous;
    try {
      return await action();
    } finally {
      completer.complete();
    }
  }

  static void _check(int generation) {
    if (_generation != generation) throw CampusException('登录状态已变化');
  }

  static Future<CampusSession> _ensure(
      String username, String password, int generation) {
    _check(generation);
    final pending = _loginInflight;
    if (pending != null && _loginInflightUser == username) return pending;

    // 在读缓存前登记，失败也由同时到达的请求共享，避免逐个重新登录。
    final future = _ensureLocked<CampusSession>(() async {
      _check(generation);
      if (_session != null && _sessionUser == username) return _session!;
      final cached = await CampusStore.loadFreshSession(username: username);
      _check(generation);
      final s = CampusSession();
      try {
        if (cached != null && cached.isNotEmpty) {
          s.importCookies(cached);
        } else {
          final res = await CasClient.loginAndSso(s, username, password);
          _check(generation);
          lastLoginNote = res.note;
          if (!res.ok) {
            throw CampusException(res.note,
                needRelogin: res.status == CasClient.badCredential);
          }
          await CampusStore.saveSession(s.exportCookies(), username: username);
          _check(generation);
        }
        _session = s;
        _sessionUser = username;
        return s;
      } catch (_) {
        s.close();
        rethrow;
      }
    });
    _loginInflight = future;
    _loginInflightUser = username;
    return future.whenComplete(() {
      if (identical(_loginInflight, future)) {
        _loginInflight = null;
        _loginInflightUser = null;
      }
    });
  }

  /// 仅读取操作允许在会话失效后重试一次。
  static Future<T> _withRelogin<T>(
    String username,
    String password,
    Future<T> Function(CampusSessionBase) run,
  ) async {
    if (kIsWeb) return _web.query(username, password, run);
    final generation = _generation;
    var session = await _ensure(username, password, generation);
    _check(generation);
    try {
      final result = await run(session);
      _check(generation);
      return result;
    } on CampusException catch (e) {
      if (!e.needRelogin) rethrow;
      _check(generation);
      // 一个迟到的失效响应不能清掉其他请求刚刚换好的会话。
      if (identical(_session, session)) {
        _session = null;
        _sessionUser = null;
        session.close();
        await CampusStore.clearSession();
      }
      session = await _ensure(username, password, generation);
      _check(generation);
      final result = await run(session);
      _check(generation);
      return result;
    }
  }

  /// 查全部学期成绩（返回结构与原实现一致，界面层无需改动）
  static Future<Map<String, dynamic>> fetchGrades(
          String username, String password) =>
      _withRelogin(username, password, (s) => JwglClient.fetchGrades(s));

  /// 查某学期考试安排
  static Future<Map<String, dynamic>> queryExams(
          String username, String password, String xnm, String xqm) =>
      _withRelogin(
          username, password, (s) => JwglClient.queryExams(s, xnm, xqm));

  /// 查某学期教材预订信息
  static Future<Map<String, dynamic>> queryTextbooks(
          String username, String password, String xnm, String xqm) =>
      _withRelogin(
          username, password, (s) => JwglClient.queryTextbooks(s, xnm, xqm));

  /// 空教室：读取教务真实楼号、节次和学期/校区上下文。
  static Future<EmptyClassroomOptions> fetchEmptyClassroomOptions(
          String username, String password,
          {bool forceRefresh = false}) =>
      _withRelogin(
          username,
          password,
          (s) => EmptyClassroomFetcher.fetchOptions(
                s,
                forceRefresh: forceRefresh,
                cacheKey: username,
              ));

  /// 空教室：按周次/星期/节次/楼号查询；学期、校区由教务页面上下文补齐。
  static Future<EmptyClassroomResult> queryEmptyClassrooms(
    String username,
    String password, {
    required List<int> weeks,
    required List<int> weekdays,
    required List<int> slots,
    required String buildingValue,
    EmptyClassroomOptions? options,
  }) =>
      _withRelogin(
          username,
          password,
          (s) => EmptyClassroomFetcher.query(
                s,
                EmptyClassroomQuery(
                  xnm: options?.xnm ?? '',
                  xqm: options?.xqm ?? '',
                  campusId: options?.campusId ?? '',
                  weeks: weeks,
                  weekdays: weekdays,
                  slots: slots,
                  buildingValue: buildingValue,
                ),
                cacheKey: username,
              ));

  /// 校验统一认证账密（登录用）。
  ///
  /// 走**一次真实的 CAS 登录**（不复用缓存 cookie）—— 否则「密码改了但旧会话仍有效」
  /// 会误判为登录成功。成功后 [_session] 被设好，后续查询直接复用，不用再过验证码。
  /// 失败抛 [CampusException]，message 已是中文可读文案。
  static Future<void> verifyLogin(String username, String password) async {
    final generation = _generation;
    _guardWeb();
    final session = CampusSession();

    // ① 只做**一步**校验：CAS 登录拿到 TGT 即证明账密正确。
    //    不再拿「换票据建教务会话」的结果判定登录 —— 那一步失败（教务子系统
    //    临时不可用等）**不代表账密错**，却会让用户以为「密码不对」。
    final res = await CasClient.login(session, username, password);
    lastLoginNote = res.note;
    if (!res.ok) {
      session.close();
      throw CampusException(res.note,
          needRelogin: res.status == CasClient.badCredential);
    }

    // ② 顺手建立教务会话：成功则后续查询免验证码；**失败不影响登录结果**。
    try {
      final ok = await CasClient.ssoTo(session, res.tgt!);
      if (ok) {
        _check(generation);
        await CampusStore.saveSession(session.exportCookies(),
            username: username);
        _check(generation);
        _session = session;
        _sessionUser = username;
        return;
      }
    } catch (_) {
      // 忽略：登录已经成功，教务会话让后续查询自己去建
    }
    session.close();
    _check(generation);
  }

  /// 取学生信息（姓名 / 学号 / 专业 / 学院 / 年级）。
  ///
  /// ⚠️ 数据来自**成绩查询**返回的 `student` 块 —— 正方教务把学生信息挂在成绩行上，
  ///    因此**没有成绩记录时拿不到**（返回 null，例如新生）。
  ///    拿不到不抛异常，由界面侧降级展示（只显示学号）。
  static Future<Map<String, dynamic>?> tryFetchStudentInfo(
      String username, String password) async {
    try {
      final r = await fetchGrades(username, password);
      final s = r['student'];
      if (s is Map) {
        final m = Map<String, dynamic>.from(s);
        if ((m['xm'] ?? '').toString().trim().isNotEmpty) return m;
      }
    } catch (_) {
      // 无成绩 / 网络异常：拿不到姓名不阻塞界面
    }
    return null;
  }

  /// 查「我的学业」学业档案（v1.10.0 新增：客户端直连教务「学生学业情况查询」）。
  ///
  /// 教务是否返回培养方案树取决于**学校有没有给这一届配培养方案**：
  /// 有 → 10 个板块 135 门课；没有 → 只能拿本学期课表按类别分组。
  /// 两种情况都返回 [StudyArchive]，由界面按 `mode` 决定怎么展示。
  static Future<StudyArchive> fetchStudy(
          String username, String password, String xnm, String xqm) =>
      _withRelogin(username, password,
          (s) => StudyClient.fetch(s, fallbackXnm: xnm, fallbackXqm: xqm));

  /// 查某学期课表（v2.0.0 新增：客户端直连教务系统）。
  /// 返回结构，界面层无需改动。
  static Future<Map<String, dynamic>> fetchSchedule(
          String username, String password, String xnm, String xqm) =>
      _withRelogin(username, password, (s) => CourseFetcher.fetch(s, xnm, xqm));

  /// 跨专业自选 · 步骤1：列出全部班级（可按关键字过滤）。
  /// 教务「班级课表打印」模块，客户端直连（v2.1.0）。
  static Future<Map<String, dynamic>> searchClassList(String username,
          String password, String xnm, String xqm, String keyword) =>
      _withRelogin(username, password,
          (s) => CourseFetcher.searchClassList(s, xnm, xqm, keyword));

  /// 跨专业自选 · 步骤2：取一个班的课表。
  static Future<Map<String, dynamic>> fetchClassCourses(String username,
          String password, String xnm, String xqm, String bhId) =>
      _withRelogin(username, password,
          (s) => CourseFetcher.fetchClassCourses(s, xnm, xqm, bhId));

  /// 查实验课（v1.0.9 新增：客户端直连实验管理系统 sygl.cwxu.edu.cn）。
  ///
  /// ⚠️ 与教务/门户一样是**独立子系统**：CAS 票据换的是 sygl 自己的
  ///   `ASP.NET_SessionId`，不能与 [fetchSchedule] 共用会话 —— 共用会有两个副作用：
  ///   ① 教务的 cookie 被一起发到 sygl；② sygl 判失效时 `_withRelogin` 会调
  ///   `CampusStore.clearSession()`，把**教务**的缓存会话一起清掉，下次查成绩白重登。
  ///   所以这里像 [fetchCardBalance] 一样自建会话，不走 [_withRelogin]。
  /// ⚠️ sygl **只开 80 端口**，必须走 http（`CampusSession` 里有白名单放行）。
  static Future<SyglLabFetchResult> fetchLabs(
      String username, String password) async {
    _guardWeb();
    Future<SyglLabFetchResult> once() async {
      final s = CampusSession();
      try {
        final err = await SyglClient.login(s, username, password);
        if (err != null) throw CampusException(err);
        return await SyglClient.fetchLabs(s);
      } finally {
        s.close();
      }
    }

    try {
      return await once();
    } on CampusException catch (e) {
      if (!e.needRelogin) rethrow;
      // 只重试一次：票据可能刚过期，重登一次通常就好。
      return once();
    }
  }

  /// 查一卡通余额（v2.0.0 新增：客户端直连融合门户）。
  ///
  /// ⚠️ 门户与教务是**两个子系统**，cookie 不通用 —— 所以这里独立建会话，
  ///   不复用 [_session]。门户会话**不做持久化缓存**（门户侧签发较敏感，
  ///   且余额查询本身低频），每次查询重新 CAS 登录建立。
  static Future<Map<String, dynamic>> fetchCardBalance(
      String username, String password) async {
    // Web：复用代理会话隧道访问融合门户（门户 cookie 罐由服务端持有）。
    // 走 _withRelogin 是为了共享「会话失效 → 静默续期 → 原地重试」这一条路径。
    if (kIsWeb) {
      return _withRelogin(username, password,
          (s) => CardBalanceClient.fetch(s, username, password));
    }
    final generation = _generation;
    final portal = _portalSession;
    if (portal != null && _portalUser == username) {
      try {
        final result =
            await CardBalanceClient.fetch(portal, username, password);
        _check(generation);
        return result;
      } on CampusException catch (e) {
        if (!e.needRelogin) rethrow;
        _check(generation);
        if (!identical(_portalSession, portal)) rethrow;
        portal.close();
        _portalSession = null;
        _portalUser = null;
      }
    }
    final s = CampusSession();
    try {
      final r = await CardBalanceClient.fetch(s, username, password);
      _check(generation);
      _portalSession = s;
      _portalUser = username;
      return r;
    } catch (_) {
      s.close();
      rethrow;
    }
  }
}
