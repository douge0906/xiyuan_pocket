import 'package:flutter/foundation.dart' show kIsWeb;
import 'auth_gate.dart';
import 'campus/campus_store.dart';
import 'campus/empty_classroom_fetcher.dart';
import 'campus/sygl_client.dart';
import 'campus/web_campus_client.dart';
import 'dorm_service.dart';
import 'storage_service.dart';
import 'widget_sync_service.dart';

/// 原生端直连学校系统，Web 端通过服务端会话代理访问教务。
class ApiService {
  /// 解析本次查询要用的账密。
  ///
  /// ① 调用方显式传入（临时查他人账号）→ 直接用；
  /// ② 否则读**本机**已保存的账号（`StorageService`，密码在系统安全存储里）。
  ///
  /// 拿不到就抛异常 —— 让页面提示去登录，而不是静默失败。
  static Future<({String username, String password})> _resolveCredential(
      String username, String password) async {
    if (username.isNotEmpty && password.isNotEmpty) {
      return (username: username, password: password);
    }
    final cfg = await StorageService.loadUserConfig();
    final u = username.isNotEmpty ? username : cfg.username;
    if (kIsWeb && u.trim() != cfg.username.trim()) {
      throw Exception('当前登录账号与查询账号不一致，请重新登录');
    }
    final p = password.isNotEmpty ? password : cfg.password;
    if (u.isEmpty || (!kIsWeb && p.isEmpty)) {
      // ⚠️ 文案统一取自 AuthGate，避免各页面/服务各写一套「未登录」提示。
      throw Exception(AuthGate.loginRequiredMessage);
    }
    return (username: u, password: p);
  }

  /// 校验统一认证账密（登录时调用）。
  ///
  /// CAS 登录成功即认为账密有效；成功后**会话被缓存**，随后查成绩/考试/课表
  /// 直接复用，不必再过一次验证码。
  /// 失败抛 `CampusException`，其 message 已是中文可读文案。
  static Future<void> verifyLogin(String username, String password) =>
      LocalCampusService.verifyLogin(username, password);

  /// Web 两步登录 · 第一步：取验证码图，建立待提交会话。
  static Future<WebLoginStart> beginWebLogin(
          String username, String password) =>
      LocalCampusService.beginWebLogin(username, password);

  /// Web 两步登录 · 第二步：回填人工识别的验证码，完成 CAS 登录。
  static Future<void> submitWebCaptcha(String code) =>
      LocalCampusService.submitWebCaptcha(code);

  /// 取学生信息（姓名 / 学号 / 专业 / 学院 / 年级）。
  ///
  /// 数据来自成绩查询返回的 `student` 块。**没有成绩记录时返回 null**（例如新生），
  /// 由界面侧降级展示。
  static Future<Map<String, dynamic>?> tryFetchStudentInfo() async {
    final c = await _resolveCredential('', '');
    return LocalCampusService.tryFetchStudentInfo(c.username, c.password);
  }

  /// 查询成绩（客户端直连教务系统）。
  static Future<Map<String, dynamic>> pushGrades({
    String username = '',
    String password = '',
  }) async {
    final c = await _resolveCredential(username, password);
    return LocalCampusService.fetchGrades(c.username, c.password);
  }

  /// 查询一卡通余额（客户端直连融合门户）。
  static Future<Map<String, dynamic>> fetchCardBalance({
    String username = '',
    String password = '',
  }) async {
    final c = await _resolveCredential(username, password);
    final revision = StorageService.accountRevision.value;
    final data =
        await LocalCampusService.fetchCardBalance(c.username, c.password);
    // 门面返回的是「余额本身」，而页面读的是 res['data']['balance'] —— 包一层对齐旧契约。
    final balance = data['balance'];
    if (balance is num &&
        revision == StorageService.accountRevision.value &&
        await StorageService.matchesUser(c.username) &&
        revision == StorageService.accountRevision.value) {
      await DormService.saveCardCache(balance.toDouble());
      await WidgetSyncService.syncCardWidget();
    }
    return {'data': data};
  }

  /// 从教务系统导入课程表（客户端直连抓取）。
  static Future<Map<String, dynamic>> fetchSchedule({
    String username = '',
    String password = '',
    required String xnm,
    required String xqm,
  }) async {
    final c = await _resolveCredential(username, password);
    // ⚠️ 页面读的是 res['data']['courses'] —— 这里必须包一层对齐旧契约。
    //    （与 fetchCardBalance 同样的处理；漏掉会导致导入「成功」但一门课都没有。）
    final data = await LocalCampusService.fetchSchedule(
        c.username, c.password, xnm, xqm);
    return {'data': data};
  }

  /// 搜索班级（跨专业自选 · 步骤1：选班）。
  ///
  /// 无服务器：客户端直连教务「班级课表打印」模块。
  /// [keyword] 留空返回全部（357 个班，本机缓存 30 分钟）。
  static Future<Map<String, dynamic>> searchClassList({
    required String xnm,
    required String xqm,
    String keyword = '',
  }) async {
    final c = await _resolveCredential('', '');
    final data = await LocalCampusService.searchClassList(
        c.username, c.password, xnm, xqm, keyword);
    return {'data': data};
  }

  /// 抓取一个班级的课表（跨专业自选 · 步骤2：取课）。
  /// 返回 data.courses 的字段与学生课表接口完全一致。
  static Future<Map<String, dynamic>> fetchClassSchedule({
    required String xnm,
    required String xqm,
    required String bhId,
  }) async {
    final c = await _resolveCredential('', '');
    final data = await LocalCampusService.fetchClassCourses(
        c.username, c.password, xnm, xqm, bhId);
    return {'data': data};
  }

  /// 从教务系统查询考试安排。
  static Future<Map<String, dynamic>> fetchExams({
    String username = '',
    String password = '',
    required String xnm,
    required String xqm,
  }) async {
    final c = await _resolveCredential(username, password);
    // ⚠️ 同上：页面读 res['data']['exams']，不包一层就会「查询成功但 0 门考试」。
    final data =
        await LocalCampusService.queryExams(c.username, c.password, xnm, xqm);
    return {'data': data};
  }

  /// 从教务系统读取「我的学业」学业档案（客户端直连抓取）。
  ///
  /// [xnm] / [xqm] 仅在教务没配培养方案（Mode B）查本学期课表时用到。
  static Future<Map<String, dynamic>> fetchStudy({
    String username = '',
    String password = '',
    required String xnm,
    required String xqm,
  }) async {
    final c = await _resolveCredential(username, password);
    // 与其他方法同一约定：页面读 res['data']。
    final data =
        await LocalCampusService.fetchStudy(c.username, c.password, xnm, xqm);
    return {'data': data};
  }

  /// 从教务系统查询教材预订信息（客户端直连抓取）。
  static Future<Map<String, dynamic>> fetchTextbooks({
    String username = '',
    String password = '',
    required String xnm,
    required String xqm,
  }) async {
    final c = await _resolveCredential(username, password);
    // 同上：页面读 res['data']['books']。
    final data = await LocalCampusService.queryTextbooks(
        c.username, c.password, xnm, xqm);
    return {'data': data};
  }

  /// 空教室：读取教务真实楼号、节次和学期/校区上下文。
  static Future<Map<String, dynamic>> fetchEmptyClassroomOptions(
      {bool forceRefresh = false}) async {
    final c = await _resolveCredential('', '');
    final options = await LocalCampusService.fetchEmptyClassroomOptions(
        c.username, c.password,
        forceRefresh: forceRefresh);
    return {'data': options.toJson()};
  }

  /// 空教室：按四项必填筛选查询空闲教室。
  static Future<Map<String, dynamic>> fetchEmptyClassrooms({
    required List<int> weeks,
    required List<int> weekdays,
    required List<int> slots,
    required String buildingValue,
    EmptyClassroomOptions? options,
  }) async {
    final c = await _resolveCredential('', '');
    final result = await LocalCampusService.queryEmptyClassrooms(
      c.username,
      c.password,
      weeks: weeks,
      weekdays: weekdays,
      slots: slots,
      buildingValue: buildingValue,
      options: options,
    );
    return {'data': result.toJson()};
  }

  /// 从实验管理系统（sygl.cwxu.edu.cn）读取实验课安排。
  ///
  /// 与其他方法不同，这里**不包 `{'data': ...}`**：调用方要的是
  /// 「解析到几条 + 站点到底回了什么栏目」，直接返回结果对象更清楚。
  static Future<SyglLabFetchResult> fetchLabs({
    String username = '',
    String password = '',
  }) async {
    final c = await _resolveCredential(username, password);
    return LocalCampusService.fetchLabs(c.username, c.password);
  }
}
