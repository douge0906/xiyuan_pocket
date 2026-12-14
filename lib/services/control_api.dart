import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../constants/control_config.dart';
import 'auth_gate.dart';
import 'device_identity.dart';

/// 控制端请求的唯一出口。
///
/// 三条规矩（与掌上徐工同构，避免"看不见的联网"）：
/// 1. **未登录不发**：本机没存统一认证账号时，请求在发 DNS 之前就返回 null；
/// 2. **失败静默**：超时、断网、非 2xx、解析失败一律返回 null，不弹提示；
/// 3. **只带设备身份**：请求头只有 `Device <token>`，没有用户账号、没有 token 透传。
///
/// 调用方拿到 null 就当"这次没有新内容"，走本地缓存或内置数据。
class ControlApi {
  ControlApi._();

  /// 401 自愈钩子：设备令牌被撤销（控制台合并设备、封禁、密钥轮换）时
  /// 重新登记设备；会话失效时用本机学号静默重新断言登录。
  ///
  /// 用可注入的钩子而不是反向 import ControlService，保持「唯一网络出口」
  /// 这一层不产生循环依赖。ControlService 启动时会安装它们。
  static Future<String?> Function()? recoverDeviceToken;
  static Future<bool> Function()? recoverSession;

  /// 门禁：控制端启用 + 本机已登录统一认证。
  static Future<bool> allowed() async {
    if (!ControlConfig.enabled) return false;
    return AuthGate.isLoggedIn();
  }

  static Future<Map<String, dynamic>?> getJson(
    String path, {
    Map<String, String>? query,
    bool withDeviceToken = true,
    bool requireLogin = true,
    bool useSessionToken = false,
    ControlReply? reply,
  }) {
    return _send('GET', path,
        query: query,
        withDeviceToken: withDeviceToken,
        requireLogin: requireLogin,
        useSessionToken: useSessionToken,
        reply: reply);
  }

  static Future<Map<String, dynamic>?> postJson(
    String path,
    Map<String, dynamic> body, {
    bool withDeviceToken = true,
    bool requireLogin = true,
    bool useSessionToken = false,
    ControlReply? reply,
  }) {
    return _send('POST', path,
        body: body,
        withDeviceToken: withDeviceToken,
        requireLogin: requireLogin,
        useSessionToken: useSessionToken,
        reply: reply);
  }

  static Future<Map<String, dynamic>?> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool withDeviceToken = true,
    bool requireLogin = true,
    bool useSessionToken = false,
    bool allowRefresh = true,
    bool allowRecovery = true,
    ControlReply? reply,
  }) async {
    final generation = DeviceIdentity.sessionGeneration;
    reply
      ?..status = null
      ..data = null
      ..code = null
      ..message = null;
    if (!ControlConfig.enabled) {
      reply
        ?..code = 'control_disabled'
        ..message = '联机服务未配置';
      return null;
    }
    if (requireLogin && !await AuthGate.isLoggedIn()) {
      reply
        ?..code = 'not_logged_in'
        ..message = '请先登录掌上锡院账号';
      return null;
    }

    try {
      final base = Uri.parse('${ControlConfig.baseUrl}$path');
      final uri = (query == null || query.isEmpty)
          ? base
          : base.replace(queryParameters: query);

      final headers = <String, String>{'Content-Type': 'application/json'};
      if (useSessionToken) {
        // 会话鉴权：只带 Bearer access，不再并行带 Device 头（Authorization 单值）。
        var access = await DeviceIdentity.loadAccessToken();
        if ((access == null || access.isEmpty) && allowRefresh) {
          // 老用户升级 / 本地会话被清：先用 refresh 换一对新令牌。
          if (await refreshTokens()) {
            access = await DeviceIdentity.loadAccessToken();
          }
        }
        if ((access == null || access.isEmpty) &&
            allowRecovery &&
            await DeviceIdentity.loadRefreshToken() == null &&
            await _recoverSession()) {
          access = await DeviceIdentity.loadAccessToken();
        }
        if (access == null || access.isEmpty) return null;
        headers['Authorization'] = 'Bearer $access';
      } else if (withDeviceToken) {
        final token = await DeviceIdentity.loadToken();
        if (token != null && token.isNotEmpty) {
          headers['Authorization'] = 'Device $token';
        }
      }

      if (generation != DeviceIdentity.sessionGeneration) return null;
      final timeout = Duration(seconds: ControlConfig.timeoutSeconds);
      final response = switch (method) {
        'POST' => await http
            .post(uri, headers: headers, body: jsonEncode(body))
            .timeout(timeout),
        _ => await http.get(uri, headers: headers).timeout(timeout),
      };

      if (generation != DeviceIdentity.sessionGeneration) return null;
      // access 只有 15 分钟：过期 / 被撤销时静默续期，再把本次请求重放一次。
      if (response.statusCode == 401 && useSessionToken && allowRefresh) {
        _debugLog('$method $path → HTTP 401，尝试续期');
        final active = await DeviceIdentity.loadAccessToken();
        if (generation != DeviceIdentity.sessionGeneration) return null;
        if ((active != null &&
                active.isNotEmpty &&
                'Bearer $active' != headers['Authorization']) ||
            (await DeviceIdentity.loadRefreshToken() == null
                ? await _recoverSession()
                : await refreshTokens())) {
          if (generation != DeviceIdentity.sessionGeneration) return null;
          return _send(method, path,
              body: body,
              query: query,
              withDeviceToken: withDeviceToken,
              requireLogin: requireLogin,
              useSessionToken: true,
              allowRefresh: false,
              allowRecovery: allowRecovery,
              reply: reply);
        }
        // 只有刷新接口明确判定失效才重新断言，断网时保留现有会话。
        _debugLog('$method $path → HTTP 401，续期失败');
        return null;
      }

      // 设备令牌被服务端撤销（合并设备 / 封禁 / 密钥轮换）：重新登记再试一次。
      // 之前只有资源页那条路会自愈，其它接口会一直静默失败。
      if (response.statusCode == 401 &&
          !useSessionToken &&
          withDeviceToken &&
          allowRecovery) {
        _debugLog('$method $path → HTTP 401，重新登记设备后重试');
        final fresh = await _recoverDevice(headers['Authorization']);
        if (fresh != null && fresh.isNotEmpty) {
          return _send(method, path,
              body: body,
              query: query,
              withDeviceToken: true,
              requireLogin: requireLogin,
              useSessionToken: false,
              allowRefresh: allowRefresh,
              allowRecovery: false,
              reply: reply);
        }
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        _debugLog('$method $path → HTTP ${response.statusCode}');
        reply?._readError(response.statusCode, response.bodyBytes);
        return null;
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) {
        reply
          ?..status = response.statusCode
          ..data = decoded;
        return decoded;
      }
      if (decoded is List) {
        final wrapped = {'items': decoded};
        reply
          ?..status = response.statusCode
          ..data = wrapped;
        return wrapped;
      }
      reply?.status = response.statusCode;
      return null;
    } catch (e) {
      // 静默：控制端只是"锦上添花"，任何失败都不该影响主流程。
      _debugLog('$method $path 失败：$e');
      reply
        ?..code = 'network_error'
        ..message = '网络连接失败，请稍后重试';
      return null;
    }
  }

  /// 续期单飞：refresh token 会被服务端轮换，并发续期会让后到的一路拿着
  /// 已作废的旧令牌再换一次，直接 401。共享同一个 Future，只发一次请求。
  static Future<bool>? _refreshing;
  static int? _refreshGeneration;

  /// 用本地 refresh token 换一对新令牌并落盘。
  ///
  /// 失败（无 refresh / 已过期 / 已撤销 / 网络异常）返回 false，调用方按无会话降级。
  static Future<bool> refreshTokens() {
    final inflight = _refreshing;
    final epoch = DeviceIdentity.sessionGeneration;
    if (inflight != null && _refreshGeneration == epoch) return inflight;
    _refreshGeneration = epoch;
    final fut = _refreshOnce().whenComplete(() {
      if (_refreshGeneration == epoch) _refreshing = null;
    });
    _refreshing = fut;
    return fut;
  }

  static Future<bool> _refreshOnce() async {
    try {
      final generation = DeviceIdentity.sessionGeneration;
      final refresh = await DeviceIdentity.loadRefreshToken();
      if (refresh == null || refresh.isEmpty) return false;
      final reply = ControlReply();
      final res = await _send(
        'POST',
        ControlConfig.pathRefresh,
        reply: reply,
        body: {'refresh_token': refresh},
        withDeviceToken: false,
        requireLogin: false,
        allowRefresh: false,
      );
      if (generation != DeviceIdentity.sessionGeneration) return false;
      if (refresh != await DeviceIdentity.loadRefreshToken()) {
        final active = await DeviceIdentity.loadAccessToken();
        return generation == DeviceIdentity.sessionGeneration && active != null;
      }
      if (generation != DeviceIdentity.sessionGeneration) return false;
      if (reply.status == 401) return _recoverSession();
      final access = res?['access_token']?.toString();
      final next = res?['refresh_token']?.toString();
      if (access == null || access.isEmpty || next == null || next.isEmpty) {
        return false;
      }
      await DeviceIdentity.saveSession(access, next,
          expiresIn: int.tryParse('${res?['expires_in']}') ?? 900);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 清掉服务端已不认的设备令牌，再让 ControlService 重新签名登记。
  /// 原始响应（网页版下载直链：只关心状态码与响应体，不需要解析成业务对象）。
  static Future<http.Response?> getRaw(
    String path, {
    Map<String, String>? query,
    bool withDeviceToken = true,
    bool requireLogin = true,
    bool useSessionToken = false,
  }) async {
    if (!ControlConfig.enabled) return null;
    if (requireLogin && !await AuthGate.isLoggedIn()) return null;

    final base = Uri.parse('${ControlConfig.baseUrl}$path');
    final uri = (query == null || query.isEmpty)
        ? base
        : base.replace(queryParameters: query);

    final headers = <String, String>{'Content-Type': 'application/json'};
    if (useSessionToken) {
      final access = await DeviceIdentity.loadAccessToken();
      if (access == null || access.isEmpty) return null;
      headers['Authorization'] = 'Bearer $access';
    } else if (withDeviceToken) {
      final token = await DeviceIdentity.loadToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Device $token';
      }
    }

    final timeout = Duration(seconds: ControlConfig.timeoutSeconds);
    final epoch = DeviceIdentity.sessionGeneration;
    final response = await http.get(uri, headers: headers).timeout(timeout);
    if (epoch != DeviceIdentity.sessionGeneration) return null;
    if (response.statusCode == 401 && !useSessionToken && withDeviceToken) {
      final fresh = await _recoverDevice(headers['Authorization']);
      if (fresh != null && fresh.isNotEmpty) {
        final retry = Map<String, String>.from(headers)
          ..['Authorization'] = 'Device $fresh';
        return http.get(uri, headers: retry).timeout(timeout);
      }
    }
    return response;
  }

  static Future<String?> _recoverDevice(String? rejected) async {
    final active = await DeviceIdentity.loadToken();
    if (active != null && active.isNotEmpty && rejected != 'Device $active') {
      return active;
    }
    final recover = recoverDeviceToken;
    if (recover == null) {
      await DeviceIdentity.clearToken();
      return null;
    }
    try {
      return await recover();
    } catch (_) {
      return null;
    }
  }

  static Future<bool> _recoverSession() async {
    final recover = recoverSession;
    if (recover == null) return false;
    try {
      return await recover();
    } catch (_) {
      return false;
    }
  }

  static void _debugLog(String message) {
    if (kDebugMode) debugPrint('[control] $message');
  }
}

/// 一次控制端请求的详细结果（可选）。
///
/// 默认的 [ControlApi.getJson] / [ControlApi.postJson] 只返回解析后的 JSON，
/// 失败一律 null；需要区分「密码错误 / 房间已满 / 断网」的调用方
/// （如五子棋联机）传一个实例进来，就能读到状态码与服务端错误码。
class ControlReply {
  int? status;
  Map<String, dynamic>? data;

  /// 服务端错误码（`error.code`）或本地错误码（`not_logged_in` 等）。
  String? code;

  /// 可直接展示的中文说明。
  String? message;

  bool get ok => status != null && status! >= 200 && status! < 300;

  void _readError(int statusCode, List<int> bytes) {
    status = statusCode;
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is Map<String, dynamic>) {
        data = decoded;
        final error = decoded['error'];
        if (error is Map) {
          code = error['code']?.toString();
          message = error['message']?.toString();
        }
      }
    } catch (_) {
      // 非 JSON 错误页（网关 502 之类）：保留状态码，文案由调用方兜底。
    }
  }
}
