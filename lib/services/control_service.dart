import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import '../constants/control_config.dart';
import 'resource_upload_stub.dart'
    if (dart.library.js_util) 'resource_upload_web.dart';
import 'cancel_token.dart';
import 'control_api.dart';
import 'device_identity.dart';
import 'storage_service.dart';

enum ControlFailureKind {
  offline,
  timeout,
  unauthorized,
  forbidden,
  quota,
  server,
  client,
  cancelled,
  unknown,
}

class ControlFailure implements Exception {
  const ControlFailure(this.kind, this.message, {this.status});

  final ControlFailureKind kind;
  final String message;
  final int? status;

  bool get canRetry =>
      kind == ControlFailureKind.offline ||
      kind == ControlFailureKind.timeout ||
      kind == ControlFailureKind.server;

  @override
  String toString() => message;
}

class ResourceFetchResult {
  const ResourceFetchResult({
    this.data,
    this.failure,
    this.syncedAt,
  });

  final Map<String, dynamic>? data;
  final ControlFailure? failure;
  final String? syncedAt;

  bool get offline => failure != null;
}

class ResourceQuota {
  const ResourceQuota({
    required this.limit,
    required this.used,
    required this.baseLimit,
    this.bonusLimit = 0,
    this.bonusPerInvite = 10,
    this.invitedCount = 0,
  });

  final int limit;
  final int used;

  /// 每日基础额度，默认 10 次（服务端 RESOURCE_DAILY_DOWNLOAD_LIMIT）。
  final int baseLimit;

  /// 邀请加成；每成功邀请 1 人加 10 次/天。
  final int bonusLimit;
  final int bonusPerInvite;
  final int invitedCount;
  int get remaining => (limit - used).clamp(0, limit);
}

class ResourceTextPreview {
  const ResourceTextPreview({
    this.text,
    this.truncated = false,
    this.failure,
  });

  final String? text;
  final bool truncated;
  final ControlFailure? failure;
}

/// 网页版下载直链：换到一条带签名的 URL，浏览器直接导航即可取到文件。
class ResourceDownloadLink {
  const ResourceDownloadLink({this.url, this.failure});

  final String? url;
  final ControlFailure? failure;
}

ControlFailure _failureForStatus(int status, String message) {
  final kind = switch (status) {
    401 => ControlFailureKind.unauthorized,
    403 => ControlFailureKind.forbidden,
    429 => ControlFailureKind.quota,
    >= 500 => ControlFailureKind.server,
    >= 400 => ControlFailureKind.client,
    _ => ControlFailureKind.unknown,
  };
  return ControlFailure(kind, message, status: status);
}

/// 控制端业务层：设备登记 / 断言登录 / 内容下发。
///
/// 只做"可有可无"的事：设备身份、会话、校历/公告/试卷这类内容。
/// **教务、成绩、待办等一切个人数据都不经过这里。**
/// 所有方法失败都返回 null 或 false，调用方据此走缓存或内置兜底。
class ControlService {
  ControlService._();

  static DateTime? _lastWarmUp;

  /// 冷启动及成功登录后验证设备与会话。前台只在临近到期时轮换。
  static Future<void> warmUp({bool force = false}) =>
      maintainSession(checkNow: force);

  static Future<void>? _maintaining;
  static int? _maintenanceGeneration;
  static bool _checkingNow = false;
  static DateTime? _lastAttempt;
  static bool _signingOut = false;

  static Future<void> maintainSession({bool checkNow = false}) {
    if (_signingOut) return Future.value();
    final epoch = DeviceIdentity.sessionGeneration;
    final pending = _maintaining;
    if (pending != null && _maintenanceGeneration == epoch) {
      if (!checkNow || _checkingNow) return pending;
      return pending.then<void>((_) async {
        if (epoch != DeviceIdentity.sessionGeneration || _signingOut) return;
        await maintainSession(checkNow: true);
      });
    }
    _maintenanceGeneration = epoch;
    _checkingNow = checkNow;
    return _maintaining = _maintain(checkNow, epoch).whenComplete(() {
      if (_maintenanceGeneration == epoch) _maintaining = null;
    });
  }

  static Future<void> _maintain(bool checkNow, int epoch) async {
    bool obsolete() => _signingOut || epoch != DeviceIdentity.sessionGeneration;
    try {
      final now = DateTime.now();
      if (!checkNow &&
          _lastAttempt != null &&
          now.difference(_lastAttempt!) < const Duration(seconds: 30)) {
        return;
      }
      if (!await ControlApi.allowed() || obsolete()) return;
      _lastAttempt = now;
      installRecoveryHooks();
      final original = await DeviceIdentity.loadToken();
      if (await ensureDevice() == null || obsolete()) return;
      final cold = _lastWarmUp == null;
      if (checkNow ||
          cold ||
          now.difference(_lastWarmUp!) >= const Duration(hours: 6)) {
        // 版本接口携带设备令牌，401 重新登记一次，403 和离线不能触发重登。
        if (await fetchVersions() == null || obsolete()) return;
        _lastWarmUp = now;
      }
      final changed = original != await DeviceIdentity.loadToken();
      final due = checkNow ||
          cold ||
          changed ||
          await DeviceIdentity.sessionDue() ||
          await DeviceIdentity.loadAccessToken() == null;
      if (!due || obsolete()) return;
      final token = await DeviceIdentity.loadRefreshToken();
      if (obsolete()) return;
      if (changed || token == null || token.isEmpty) {
        await _recoverSessionOnce();
      } else {
        await ControlApi.refreshTokens();
      }
    } catch (_) {
      // 本机存储或网络暂不可用，等待下一次前台检查。
    }
  }

  static Future<String?>? _registering;

  /// 手动重新登记设备身份：清掉本地令牌，再走一次签名注册。
  ///
  /// 只碰「这台手机是谁」，不碰登录态 —— 设备身份和学校统一认证是两套东西，
  /// 所以重新登记**不需要重新登录**。
  ///
  /// 为什么还要这个按钮：401 时 `fetchResourcesResult()` 已经会自动重登一次，
  /// 但如果那次恰好因为网络抖动失败，用户只能干等。给一个能自己按的入口，
  /// 比让他去「设置 → 清除数据」体面得多。
  /// 网页版下载直链。
  ///
  /// 浏览器做顶层导航带不了 `Authorization`，网页版也没有本地文件系统，
  /// 所以这里只做一件事：拿一次设备令牌，换一条 10 分钟内有效的签名 URL，
  /// 之后由浏览器自己把文件取下来（配额与计数在真正下载时消费）。
  static Future<ResourceDownloadLink> fetchResourceDownloadLink(
      {required int fileId}) async {
    if (!ControlConfig.enabled) {
      return const ResourceDownloadLink(
        failure: ControlFailure(ControlFailureKind.unknown, '资源服务未启用'),
      );
    }
    try {
      final response =
          await ControlApi.getRaw('/api/v1/resources/files/$fileId/link');
      if (response == null) {
        return const ResourceDownloadLink(
          failure:
              ControlFailure(ControlFailureKind.unauthorized, '设备身份未就绪，无法下载'),
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        String message = '下载链接获取失败，请稍后重试';
        try {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes));
          if (decoded is Map && decoded['error'] is Map) {
            final m = decoded['error']['message'];
            if (m != null && m.toString().isNotEmpty) message = m.toString();
          }
        } catch (_) {}
        return ResourceDownloadLink(
          failure: _failureForStatus(response.statusCode, message),
        );
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final data = decoded is Map ? decoded['data'] : null;
      final url = data is Map ? data['url']?.toString() : null;
      if (url == null || url.isEmpty) {
        return const ResourceDownloadLink(
          failure: ControlFailure(ControlFailureKind.unknown, '下载链接无效'),
        );
      }
      return ResourceDownloadLink(url: url);
    } catch (e) {
      return ResourceDownloadLink(
        failure: ControlFailure(ControlFailureKind.offline, '网络异常：$e'),
      );
    }
  }

  static Future<String?> reRegisterDevice() {
    return _renewingDevice ??=
        _renewDevice().whenComplete(() => _renewingDevice = null);
  }

  static Future<String?>? _renewingDevice;
  static Future<String?> _renewDevice() async {
    final previous = _registering;
    if (previous != null) await previous;
    await DeviceIdentity.clearToken();
    return ensureDevice();
  }

  /// 把 401 自愈能力装进 [ControlApi]（幂等）。
  ///
  /// 设备令牌被撤销就重新登记；会话续期失败就用本机学号静默重新断言。
  /// 不这样做的话，控制台合并设备/封禁之后，用户只能手动去资源页点重试。
  static void installRecoveryHooks() {
    ControlApi.recoverDeviceToken = reRegisterDevice;
    ControlApi.recoverSession = _recoverSessionOnce;
  }

  static Future<bool>? _recoveringSession;

  /// 静默重登单飞：并发 401 只发一次断言登录，避免一次故障建出一堆会话。
  static Future<bool> _recoverSessionOnce() {
    if (_signingOut) return Future.value(false);
    final inflight = _recoveringSession;
    if (inflight != null) return inflight;
    final epoch = DeviceIdentity.sessionGeneration;
    final fut = _recoverSession().whenComplete(() {
      if (epoch == DeviceIdentity.sessionGeneration) _recoveringSession = null;
    });
    _recoveringSession = fut;
    return fut;
  }

  static Future<bool> _recoverSession() async {
    final epoch = DeviceIdentity.sessionGeneration;
    final cfg = await StorageService.loadUserConfig();
    if (epoch != DeviceIdentity.sessionGeneration || _signingOut) return false;
    final studentId = cfg.username.trim();
    if (studentId.isEmpty) return false;
    debugPrint('[control] 会话已失效，用本机学号静默重新登录');
    return loginWithStudentId(studentId);
  }

  static Future<String?> ensureDevice() {
    installRecoveryHooks();
    _registering ??= _ensureDeviceOnce().whenComplete(() {
      // 失败不缓存：下次调用重新尝试（成功时 token 已落盘，会走上面的短路）。
      _registering = null;
    });
    return _registering!;
  }

  static Future<String?> _ensureDeviceOnce() async {
    if (!await ControlApi.allowed()) return null;

    final existing = await DeviceIdentity.loadToken();
    if (existing != null && existing.isNotEmpty) return existing;

    try {
      final identity = await DeviceIdentity.load();
      final info = await PackageInfo.fromPlatform();
      final createdAt = isoTimestamp();

      final signature = identity.signLines([
        ControlConfig.deviceSignPrefix,
        identity.installationId,
        identity.publicKeyEncoded,
        'android',
        '${info.version}+${info.buildNumber}',
        createdAt,
      ]);

      final res = await ControlApi.postJson(
        ControlConfig.pathDeviceRegister,
        {
          'installation_id': identity.installationId,
          'public_key': identity.publicKeyEncoded,
          'platform': 'android',
          'app_version': '${info.version}+${info.buildNumber}',
          'created_at': createdAt,
          'signature': signature,
        },
        withDeviceToken: false,
      );
      final token = res?['token']?.toString();
      if (token == null || token.isEmpty) return null;
      await DeviceIdentity.saveToken(token);
      final serial = res?['device_serial']?.toString();
      if (serial != null) await DeviceIdentity.saveSerial(serial);
      return token;
    } catch (err) {
      // 注册失败保持静默：这是后台预热路径，不该弹任何提示。
      // 但要留一行日志 —— 2026-11-30 用户报「缺少设备令牌」时，
      // 现场就是这个 catch 把真实原因吞掉了，只能从服务端 401 反推。
      debugPrint('[control] 设备注册失败：$err');
      return null;
    }
  }

  /// 断言登录：拿一次性挑战 → 用设备私钥签名 → 换会话令牌。
  ///
  /// 只在完成本机统一认证登录后调用；原始学号只在本机参与伪名计算，
  /// 请求与签名里都不再出现。
  static Future<bool> loginWithStudentId(
    String studentId, {
    String displayName = '',
  }) async {
    final generation = DeviceIdentity.sessionGeneration;
    if (studentId.trim().isEmpty) return false;
    if (await DeviceIdentity.loadSerial() == null &&
        await DeviceIdentity.loadToken() != null) {
      await reRegisterDevice();
    }
    if (generation != DeviceIdentity.sessionGeneration || _signingOut) {
      return false;
    }
    final deviceToken = await ensureDevice();
    if (deviceToken == null) return false;

    final challengeRes = await ControlApi.postJson(
      ControlConfig.pathChallenges,
      const {},
    );
    final challengeId = challengeRes?['challenge_id']?.toString() ?? '';
    final challenge = challengeRes?['challenge']?.toString() ?? '';
    if (challengeId.isEmpty || challenge.isEmpty) return false;

    final identity = await DeviceIdentity.load();
    final serial = await DeviceIdentity.loadSerial() ?? '';
    if (serial.isEmpty) return false;

    final alias = DeviceIdentity.studentAlias(studentId);
    final assertedAt = isoTimestamp();
    final signature = identity.signLines([
      ControlConfig.loginSignPrefixV2,
      challengeId,
      challenge,
      serial,
      alias,
      displayName,
      assertedAt,
    ]);

    if (generation != DeviceIdentity.sessionGeneration || _signingOut) {
      return false;
    }
    final res = await ControlApi.postJson(
      ControlConfig.pathAssertions,
      {
        'assertion_version': ControlConfig.assertionVersion,
        'challenge_id': challengeId,
        'challenge': challenge,
        'device_serial': serial,
        'student_alias': alias,
        'display_name': displayName,
        'asserted_at': assertedAt,
        'signature': signature,
      },
    );
    final access = res?['access_token']?.toString();
    final refresh = res?['refresh_token']?.toString();
    if (access == null || access.isEmpty || refresh == null || refresh.isEmpty) {
      return false;
    }
    if (generation != DeviceIdentity.sessionGeneration ||
        _signingOut ||
        (await StorageService.loadUserConfig()).username.trim() !=
            studentId.trim()) {
      return false;
    }
    if (generation != DeviceIdentity.sessionGeneration) return false;
    await DeviceIdentity.saveSession(access, refresh,
        expiresIn: int.tryParse('${res?['expires_in']}') ?? 900);
    return true;
  }

  /// 用 refresh token 换新的一对令牌（服务端会轮换旧的）。
  static Future<bool> refreshSession() => ControlApi.refreshTokens();

  /// 退出本机账号时调用：撤销服务端会话并清本地令牌。
  static Future<void> logout() async {
    _signingOut = true;
    DeviceIdentity.invalidateSession();
    _recoveringSession = null;
    _lastAttempt = null;
    _lastWarmUp = null;
    try {
      if (await DeviceIdentity.loadToken() != null) {
        await ControlApi.postJson(ControlConfig.pathRevoke, const {});
      }
    } finally {
      try {
        await DeviceIdentity.clearSession();
      } finally {
        _signingOut = false;
      }
    }
  }

  /// 版本探测：只返回各类内容的版本号。
  static Future<Map<String, String>?> fetchVersions() async {
    await ensureDevice();
    final res = await ControlApi.getJson(ControlConfig.pathConfigVersions);
    if (res == null) return null;
    return res.map((key, value) => MapEntry(key, value?.toString() ?? ''));
  }

  /// 最新版本信息（公开接口，未登录也能查）。
  static Future<Map<String, dynamic>?> fetchAppRelease() {
    return ControlApi.getJson(
      ControlConfig.pathAppRelease,
      withDeviceToken: false,
      requireLogin: false,
    );
  }

  /// 提交匿名反馈。
  static Future<bool> submitFeedback(
    String content, {
    String contact = '',
  }) async {
    final text = content.trim();
    if (text.isEmpty) return false;
    final info = await PackageInfo.fromPlatform();
    final res = await ControlApi.postJson(
      ControlConfig.pathFeedback,
      {
        'content': text,
        'contact': contact.trim(),
        'app_version': '${info.version}+${info.buildNumber}',
      },
      withDeviceToken: false,
      requireLogin: false,
    );
    return res?['ok'] == true;
  }

  /// 公告 / 消息列表。
  static Future<List<dynamic>?> fetchMessages() async {
    await ensureDevice();
    final res = await ControlApi.getJson(ControlConfig.pathMessages);
    final items = res?['items'];
    return items is List ? items : null;
  }

  /// 贡献者名单（控制台可编辑的公开内容）。
  ///
  /// 失败返回 null，页面直接显示内置名单。
  static Future<List<dynamic>?> fetchContributors() async {
    if (!ControlConfig.enabled) return null;
    final res = await ControlApi.getJson(
      ControlConfig.pathContributors,
      requireLogin: false,
    );
    return contributorItems(res);
  }

  static List<dynamic>? contributorItems(Map<String, dynamic>? res) {
    // 旧版两人名单没有分工。仅跳过这份内容，新的控制台名单仍然优先。
    if (res?['version'] == '4f783f4d') return null;
    final items = res?['items'];
    return items is List ? items : null;
  }

  /// 无锡学院共享天气（和风优先，Open-Meteo 兜底）。
  ///
  /// 只读公共快照，不上传设备或账号信息。
  static Future<Map<String, dynamic>?> fetchWeather() async {
    if (!ControlConfig.enabled) return null;
    return ControlApi.getJson(
      ControlConfig.pathWeather,
      withDeviceToken: false,
      requireLogin: false,
    );
  }

  /// 校历数据（学期日历 + 假期 + 周次）。公开接口，未登录也可读取。
  static Future<Map<String, dynamic>?> fetchSchoolCalendar() async {
    final res = await ControlApi.getJson(
      ControlConfig.pathSchoolCalendar,
      requireLogin: false,
    );
    return res?['calendar'] is Map<String, dynamic>
        ? res!['calendar'] as Map<String, dynamic>
        : res;
  }

  /// 试卷库目录。
  static Future<List<dynamic>?> fetchExamPaperFolders() async {
    await ensureDevice();
    final res = await ControlApi.getJson(ControlConfig.pathExamPapers);
    final items = res?['items'];
    return items is List ? items : null;
  }

  /// 资源列表请求：保留状态码与网络错误类型，供缓存/离线提示使用。
  static Future<ResourceFetchResult> fetchResourcesResult() async {
    if (!ControlConfig.enabled) {
      return const ResourceFetchResult(
        failure: ControlFailure(ControlFailureKind.unknown, '资源服务未启用'),
      );
    }
    final uri =
        Uri.parse('${ControlConfig.baseUrl}${ControlConfig.pathResources}');
    var token = await ensureDevice();
    if (token == null || token.isEmpty) {
      return const ResourceFetchResult(
        failure: ControlFailure(
            ControlFailureKind.unauthorized, '这台手机还没完成设备登记，点重试试试'),
      );
    }
    try {
      Future<http.Response> send(String t) => http.get(uri, headers: {
            'Authorization': 'Device $t',
          }).timeout(Duration(seconds: ControlConfig.timeoutSeconds));

      var response = await send(token);
      // 🔴 401 = 本地这份令牌服务端已经不认了。三种成因见 LOG：
      //    清过数据/换过账号后令牌残留、服务端令牌被轮换、注册请求半途失败。
      //    只把这句「缺少设备令牌」原样摆给用户毫无意义 —— 删掉重登一次即可自愈。
      if (response.statusCode == 401) {
        debugPrint('[control] 资源同步拿到 401，清掉本地设备令牌重新登记');
        final active = await DeviceIdentity.loadToken();
        final fresh = active != null && active != token
            ? active
            : await reRegisterDevice();
        if (fresh != null && fresh.isNotEmpty) {
          token = fresh;
          response = await send(token);
        }
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        String message = '资源同步失败（HTTP ${response.statusCode}）';
        try {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes));
          if (decoded is Map && decoded['error'] is Map) {
            final m = decoded['error']['message'];
            if (m != null && m.toString().isNotEmpty) message = m.toString();
          }
        } catch (_) {}
        // 服务端那两句（缺少设备令牌 / 设备令牌无效）对用户没有意义，换成能行动的。
        if (message.contains('设备令牌')) {
          message = response.statusCode == 403
              ? '这台手机被限制使用资源库，有疑问可以在意见反馈里说'
              : '设备身份重新登记后还是没通过，点「重新登记」再试一次';
        }
        return ResourceFetchResult(
          failure: _failureForStatus(response.statusCode, message),
        );
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        return const ResourceFetchResult(
          failure: ControlFailure(ControlFailureKind.unknown, '资源数据格式异常'),
        );
      }
      return ResourceFetchResult(data: decoded, syncedAt: isoTimestamp());
    } on TimeoutException {
      return const ResourceFetchResult(
        failure: ControlFailure(ControlFailureKind.timeout, '资源同步超时，请稍后重试'),
      );
    } on SocketException {
      return const ResourceFetchResult(
        failure: ControlFailure(ControlFailureKind.offline, '当前无网络，显示上次同步内容'),
      );
    } catch (e) {
      if (kDebugMode) debugPrint('[control] 资源同步失败：$e');
      return const ResourceFetchResult(
        failure: ControlFailure(ControlFailureKind.unknown, '资源同步失败，请稍后重试'),
      );
    }
  }

  /// 当前设备今日下载额度；失败返回 null，页面不强行挡下载。
  static Future<ResourceQuota?> fetchResourceQuota() async {
    if (!ControlConfig.enabled) return null;
    final token = await ensureDevice();
    if (token == null || token.isEmpty) return null;
    final uri = Uri.parse('${ControlConfig.baseUrl}/api/v1/resources/quota');
    try {
      final response = await http.get(uri, headers: {
        'Authorization': 'Device $token',
      }).timeout(Duration(seconds: ControlConfig.timeoutSeconds));
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) return null;
      final limit = (decoded['limit'] as num?)?.toInt() ?? 5;
      final used = (decoded['used'] as num?)?.toInt() ?? 0;
      final baseLimit = (decoded['baseLimit'] as num?)?.toInt() ?? limit;
      final bonusLimit = (decoded['bonusLimit'] as num?)?.toInt() ?? 0;
      final bonusPerInvite = (decoded['bonusPerInvite'] as num?)?.toInt() ?? 10;
      final invitedCount = (decoded['invitedCount'] as num?)?.toInt() ?? 0;
      return ResourceQuota(
        limit: limit,
        used: used,
        baseLimit: baseLimit,
        bonusLimit: bonusLimit,
        bonusPerInvite: bonusPerInvite,
        invitedCount: invitedCount,
      );
    } catch (_) {
      return null;
    }
  }

  /// DOCX 文本预览。服务端只接受 .docx；.doc 返回 415，页面提示下载。
  static Future<ResourceTextPreview> fetchResourceTextPreview({
    required int fileId,
  }) async {
    if (!ControlConfig.enabled) {
      return const ResourceTextPreview(
        failure: ControlFailure(ControlFailureKind.unknown, '资源服务未启用'),
      );
    }
    final token = await ensureDevice();
    if (token == null || token.isEmpty) {
      return const ResourceTextPreview(
        failure:
            ControlFailure(ControlFailureKind.unauthorized, '设备身份未就绪，无法预览'),
      );
    }
    final uri = Uri.parse(
        '${ControlConfig.baseUrl}/api/v1/resources/files/$fileId/text');
    try {
      final response = await http.get(uri, headers: {
        'Authorization': 'Device $token',
      }).timeout(Duration(seconds: ControlConfig.timeoutSeconds));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        String message = '该格式暂不支持在线预览，请下载后打开';
        try {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes));
          if (decoded is Map && decoded['error'] is Map) {
            final m = decoded['error']['message'];
            if (m != null && m.toString().isNotEmpty) message = m.toString();
          }
        } catch (_) {}
        return ResourceTextPreview(
            failure: _failureForStatus(response.statusCode, message));
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) {
        return const ResourceTextPreview(
          failure: ControlFailure(ControlFailureKind.unknown, '预览数据格式异常'),
        );
      }
      return ResourceTextPreview(
        text: (decoded['text'] ?? '').toString(),
        truncated: decoded['truncated'] == true,
      );
    } on TimeoutException {
      return const ResourceTextPreview(
        failure: ControlFailure(ControlFailureKind.timeout, '预览超时，请稍后重试'),
      );
    } on SocketException {
      return const ResourceTextPreview(
        failure: ControlFailure(ControlFailureKind.offline, '当前无网络，无法预览'),
      );
    } catch (_) {
      return const ResourceTextPreview(
        failure: ControlFailure(ControlFailureKind.unknown, '预览失败，请下载后打开'),
      );
    }
  }

  /// 举报/反馈资源：`reason` 为 broken/mismatch/duplicate/copyright/other。
  static Future<ControlFailure?> reportResource({
    required int uploadId,
    required int fileId,
    required String reason,
    String detail = '',
  }) async {
    if (!ControlConfig.enabled) {
      return const ControlFailure(ControlFailureKind.unknown, '资源服务未启用');
    }
    final token = await ensureDevice();
    if (token == null || token.isEmpty) {
      return const ControlFailure(
          ControlFailureKind.unauthorized, '设备身份未就绪，无法反馈');
    }
    final uri = Uri.parse('${ControlConfig.baseUrl}/api/v1/resources/reports');
    try {
      final response = await http
          .post(
            uri,
            headers: {
              'Authorization': 'Device $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'uploadId': uploadId,
              'fileId': fileId,
              'reason': reason,
              'detail': detail,
            }),
          )
          .timeout(Duration(seconds: ControlConfig.timeoutSeconds));
      if (response.statusCode >= 200 && response.statusCode < 300) return null;
      String message = '反馈提交失败（HTTP ${response.statusCode}）';
      try {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map && decoded['error'] is Map) {
          final m = decoded['error']['message'];
          if (m != null && m.toString().isNotEmpty) message = m.toString();
        }
      } catch (_) {}
      return _failureForStatus(response.statusCode, message);
    } on TimeoutException {
      return const ControlFailure(ControlFailureKind.timeout, '反馈超时，请稍后重试');
    } on SocketException {
      return const ControlFailure(ControlFailureKind.offline, '当前无网络，无法提交反馈');
    } catch (_) {
      return const ControlFailure(ControlFailureKind.unknown, '反馈提交失败，请稍后重试');
    }
  }

  /// 上传资源到控制台审核。返回 null 表示成功，返回字符串表示失败原因。
  ///
  /// [paperFiles] 教材 PDF 或试卷；[answerFiles] 只用于试卷的随卷答案。
  /// 一次提交总大小不得超过 80MB。
  static Future<String?> uploadResource({
    required String courseName,
    required String bookName,
    required String area,
    String note = '',
    String contributor = '',
    required List<PlatformFile> paperFiles,
    List<PlatformFile> answerFiles = const [],
    CancelToken? cancelToken,
    void Function(int sent, int total, int fileIndex, int totalFiles)?
        onProgress,
  }) async {
    final allFiles = [...paperFiles, ...answerFiles];
    if (allFiles.isEmpty) return '请选择文件';
    if (cancelToken?.isCancelled == true) return '已取消上传';
    http.Client? uploadClient;
    void abort() => uploadClient?.close();
    const maxTotal = 80 * 1024 * 1024;
    final totalSize = allFiles.fold<int>(0, (sum, f) => sum + f.size);
    if (totalSize > maxTotal) {
      return '文件总大小 ${(totalSize / 1024 / 1024).toStringAsFixed(1)}MB，'
          '超过 80MB 上限';
    }
    try {
      if (!await ControlApi.allowed()) return '未登录统一认证，无法上传';
      // 🔴 v1.0.9：必须走 ensureDevice() 而不是直读本地 token。
      //    直读时新装设备/首次上传的 token 还没注册过（warmUp 是 unawaited），
      //    必然报「设备未登录，无法上传」——服务端注册链路根本没被触发。
      final token = await ensureDevice();
      if (token == null || token.isEmpty) {
        return '设备注册失败，请检查网络后重试';
      }
      if (cancelToken?.isCancelled == true) return '已取消上传';
      cancelToken?.addListener(abort);

      final uri = Uri.parse(
          '${ControlConfig.baseUrl}${ControlConfig.pathResourceUploads}');
      final request = http.MultipartRequest('POST', uri)
        ..headers['Authorization'] = 'Device $token'
        ..fields['course_name'] = courseName.trim()
        ..fields['book_name'] = bookName.trim()
        ..fields['area'] = area
        ..fields['note'] = note.trim()
        ..fields['contributor'] = contributor.trim();

      if (kIsWeb) {
        return await sendResourceFiles(uri, request.headers, request.fields,
            paperFiles, answerFiles, cancelToken, onProgress);
      }

      Future<void> addFile(String field, PlatformFile file) async {
        final path = file.path;
        if (path == null || path.isEmpty) return;
        request.files.add(
          await http.MultipartFile.fromPath(field, path, filename: file.name),
        );
      }

      for (final file in paperFiles) {
        await addFile('files', file);
      }
      for (final file in answerFiles) {
        await addFile('answer_files', file);
      }
      if (request.files.isEmpty) return '没有可上传的文件';
      if (cancelToken?.isCancelled == true) return '已取消上传';

      final byteStream = request.finalize();
      final total = request.contentLength;
      final streamed = http.StreamedRequest('POST', uri);
      streamed.headers.addAll(request.headers);
      streamed.contentLength = total;

      final sizes = allFiles.map((f) => f.size).toList();
      final cumulative = <int>[];
      var running = 0;
      for (final size in sizes) {
        running += size;
        cumulative.add(running);
      }
      var sent = 0;
      var lastIndex = 0;
      byteStream.listen(
        (chunk) {
          sent += chunk.length;
          while (lastIndex < cumulative.length - 1 &&
              sent > cumulative[lastIndex]) {
            lastIndex++;
          }
          onProgress?.call(
            sent,
            total,
            (lastIndex + 1).clamp(1, allFiles.length),
            allFiles.length,
          );
          streamed.sink.add(chunk);
        },
        onDone: streamed.sink.close,
        onError: streamed.sink.addError,
      );

      final client = uploadClient = http.Client();
      final response =
          await client.send(streamed).timeout(const Duration(seconds: 900));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (kDebugMode) {
          debugPrint('[control] 资源上传失败：HTTP ${response.statusCode}');
        }
        try {
          final body = await response.stream.bytesToString();
          final decoded = jsonDecode(body);
          if (decoded is Map) {
            final error = decoded['error'];
            if (error is Map &&
                (error['message'] ?? '').toString().isNotEmpty) {
              return error['message'].toString();
            }
          }
        } catch (_) {}
        return '上传失败（HTTP ${response.statusCode}）';
      }
      onProgress?.call(total, total, allFiles.length, allFiles.length);
      try {
        final body = await response.stream.bytesToString();
        final decoded = jsonDecode(body);
        if (decoded is Map && decoded['ok'] == true) {
          return null;
        }
      } catch (_) {}
      return '上传失败，服务未返回成功状态';
    } on TimeoutException {
      if (cancelToken?.isCancelled == true) return '已取消上传';
      return '上传超时，已保留文件，可重试';
    } on SocketException {
      if (cancelToken?.isCancelled == true) return '已取消上传';
      return '当前无网络，已保留文件，联网后可重试';
    } catch (e) {
      if (cancelToken?.isCancelled == true) return '已取消上传';
      if (kDebugMode) debugPrint('[control] 资源上传异常：$e');
      return '上传失败，请检查网络后重试';
    } finally {
      cancelToken?.removeListener(abort);
      uploadClient?.close();
    }
  }

  /// 我的上传记录与贡献/下载统计。
  static Future<Map<String, dynamic>?> fetchMyUploads() async {
    await ensureDevice();
    return ControlApi.getJson('/api/v1/resource-uploads/mine');
  }

  /// 下载审核通过的资源到本机路径。返回 null 表示成功。
  ///
  /// [preview] = true 时用于阅读缓存，不占每日下载额度；保存到本机才计数。
  static Future<ControlFailure?> downloadResourceFile({
    required int fileId,
    required String targetPath,
    bool preview = false,
    CancelToken? cancelToken,
    void Function(int received, int total)? onProgress,
  }) async {
    if (!ControlConfig.enabled) {
      return const ControlFailure(ControlFailureKind.unknown, '资源服务未启用');
    }
    if (cancelToken?.isCancelled == true) {
      return const ControlFailure(ControlFailureKind.cancelled, '已取消下载');
    }
    final token = await ensureDevice();
    if (token == null || token.isEmpty) {
      return const ControlFailure(
          ControlFailureKind.unauthorized, '请先登录统一认证后再下载');
    }
    final uri =
        Uri.parse('${ControlConfig.baseUrl}/api/v1/resources/files/$fileId'
            '?mode=${preview ? 'preview' : 'download'}');
    final request = http.Request('GET', uri)
      ..headers['Authorization'] = 'Device $token';
    // 不自动跟随跳转：后端会把「已上 CDN」的文件 307 到对象存储/CDN，
    // 设备令牌只应发给控制端，不能跟着重定向泄漏到第三方域名。
    request.followRedirects = false;
    final client = http.Client();
    void abort() => client.close();
    cancelToken?.addListener(abort);
    IOSink? sink;
    try {
      var response = await client
          .send(request)
          .timeout(Duration(seconds: ControlConfig.timeoutSeconds));
      if (cancelToken?.isCancelled == true) {
        return const ControlFailure(ControlFailureKind.cancelled, '已取消下载');
      }
      if (const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        final location = response.headers['location'] ?? '';
        try {
          await response.stream.drain<void>();
        } catch (_) {}
        if (location.isEmpty) {
          return const ControlFailure(ControlFailureKind.server, '下载地址无效，请重试');
        }
        final redirected = Uri.parse(location);
        if (redirected.scheme != 'https' && redirected.scheme != 'http') {
          return const ControlFailure(ControlFailureKind.server, '下载地址无效，请重试');
        }
        // 第二阶段直连 CDN，不带 Authorization；配额/鉴权已在控制端完成。
        response = await client
            .send(http.Request('GET', redirected))
            .timeout(Duration(seconds: ControlConfig.timeoutSeconds));
        if (cancelToken?.isCancelled == true) {
          return const ControlFailure(ControlFailureKind.cancelled, '已取消下载');
        }
      }
      if (response.statusCode != 200) {
        String message = '下载失败（HTTP ${response.statusCode}）';
        try {
          final body = await response.stream.bytesToString();
          final decoded = jsonDecode(body);
          if (decoded is Map && decoded['error'] is Map) {
            final m = decoded['error']['message'];
            if (m != null && m.toString().isNotEmpty) message = m.toString();
          }
        } catch (_) {}
        return _failureForStatus(response.statusCode, message);
      }
      final total = response.contentLength ?? 0;
      final file = File(targetPath);
      await file.parent.create(recursive: true);
      sink = file.openWrite();
      var received = 0;
      // 🔴 v1.0.9：流本身也要超时。此前只有 `client.send` 那一次有 12 秒超时，
      //    响应头到达后如果服务端卡住不发字节，`await for` 会永远挂着 ——
      //    而上层的「正在保存」对话框 `barrierDismissible: false`，
      //    用户只能杀进程。这里给每一块数据之间也加超时（不限制总时长，
      //    大文件仍然可以慢慢下完）。
      await for (final chunk in response.stream.timeout(
        Duration(seconds: ControlConfig.timeoutSeconds),
        onTimeout: (sinkStream) => sinkStream.addError(
          TimeoutException('下载数据流中断'),
        ),
      )) {
        if (cancelToken?.isCancelled == true) {
          return const ControlFailure(ControlFailureKind.cancelled, '已取消下载');
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      // 🔴 2026-11-04 审查 P1：此前「流正常结束」就当成成功，从不和
      //    Content-Length 对账。服务端用 FileResponse 一次性 sendfile，
      //    中途被掐（切网、锁屏、nginx 超时）时 Dart 侧常常是 stream 正常
      //    done 而不是抛错 → 这里返回 null（成功）→ 上层把 .part rename 成
      //    正式文件 → 缓存判定只认「文件非空」，于是一个截断的坏 PDF 会被
      //    **永久命中**：预览一直是坏文件，「保存到本机」连请求都不发就弹
      //    「已保存到…」。必须在这里发现并拒绝。
      if (total > 0 && received != total) {
        if (kDebugMode) {
          debugPrint('[control] 下载不完整：收到 $received / 应为 $total');
        }
        return const ControlFailure(ControlFailureKind.server, '下载不完整，请重试');
      }
      return null;
    } on TimeoutException {
      if (cancelToken?.isCancelled == true) {
        return const ControlFailure(ControlFailureKind.cancelled, '已取消下载');
      }
      return const ControlFailure(ControlFailureKind.timeout, '下载超时，请检查网络后重试');
    } on SocketException {
      if (cancelToken?.isCancelled == true) {
        return const ControlFailure(ControlFailureKind.cancelled, '已取消下载');
      }
      return const ControlFailure(ControlFailureKind.offline, '当前无网络，无法下载');
    } catch (e) {
      if (cancelToken?.isCancelled == true) {
        return const ControlFailure(ControlFailureKind.cancelled, '已取消下载');
      }
      if (kDebugMode) debugPrint('[control] 资源下载异常：$e');
      return const ControlFailure(ControlFailureKind.unknown, '下载失败，请稍后重试');
    } finally {
      cancelToken?.removeListener(abort);
      try {
        await sink?.close();
      } catch (_) {}
      client.close();
    }
  }

  /// 健康检查（调试用；正常流程不调用）。
  static Future<bool> ping() async {
    final res = await ControlApi.getJson(ControlConfig.pathHealth);
    return res != null;
  }

  /// 带时区偏移的 ISO 时间串（服务端要求签名时间在 ±5 分钟内）。
  static String isoTimestamp() {
    final now = DateTime.now();
    final offset = now.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final abs = offset.abs();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${now.year.toString().padLeft(4, '0')}-${two(now.month)}-${two(now.day)}'
        'T${two(now.hour)}:${two(now.minute)}:${two(now.second)}'
        '$sign${two(abs.inHours)}:${two(abs.inMinutes % 60)}';
  }
}
