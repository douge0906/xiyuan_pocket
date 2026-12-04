import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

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

  /// 单测注入点：给了就所有请求走它，不给走 `package:http` 的顶层函数。
  @visibleForTesting
  static http.Client? debugClient;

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
  }) {
    return _send('GET', path,
        query: query,
        withDeviceToken: withDeviceToken,
        requireLogin: requireLogin,
        useSessionToken: useSessionToken);
  }

  static Future<Map<String, dynamic>?> postJson(
    String path,
    Map<String, dynamic> body, {
    bool withDeviceToken = true,
    bool requireLogin = true,
    bool useSessionToken = false,
  }) {
    return _send('POST', path,
        body: body,
        withDeviceToken: withDeviceToken,
        requireLogin: requireLogin,
        useSessionToken: useSessionToken);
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
    bool allowDeviceRefresh = true,
  }) async {
    final response = await _sendRaw(
      method,
      path,
      body: body,
      query: query,
      withDeviceToken: withDeviceToken,
      requireLogin: requireLogin,
      useSessionToken: useSessionToken,
      allowRefresh: allowRefresh,
      allowDeviceRefresh: allowDeviceRefresh,
    );
    if (response == null) return null;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _debugLog('$method $path → HTTP ${response.statusCode}');
      return null;
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is List) return {'items': decoded};
    } catch (e) {
      _debugLog('$method $path 解析失败：$e');
    }
    return null;
  }

  /// 需要自己读错误体（400/404/429 的 message）的调用方用这个：
  /// 与 [_send] 共用同一套「会话续期 + 设备令牌重新登记」逻辑，
  /// 非 2xx 也原样返回，由调用方决定文案。
  static Future<http.Response?> getRaw(
    String path, {
    Map<String, String>? query,
    bool withDeviceToken = true,
    bool requireLogin = true,
    bool useSessionToken = false,
  }) =>
      _sendRaw(
        'GET',
        path,
        query: query,
        withDeviceToken: withDeviceToken,
        requireLogin: requireLogin,
        useSessionToken: useSessionToken,
      );

  static Future<http.Response?> _sendRaw(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool withDeviceToken = true,
    bool requireLogin = true,
    bool useSessionToken = false,
    bool allowRefresh = true,
    bool allowDeviceRefresh = true,
  }) async {
    if (!ControlConfig.enabled) return null;
    if (requireLogin && !await AuthGate.isLoggedIn()) return null;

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
        if (access == null || access.isEmpty) return null;
        headers['Authorization'] = 'Bearer $access';
      } else if (withDeviceToken) {
        final token = await DeviceIdentity.loadToken();
        if (token != null && token.isNotEmpty) {
          headers['Authorization'] = 'Device $token';
        }
      }

      final timeout = Duration(seconds: ControlConfig.timeoutSeconds);
      final client = debugClient;
      final Future<http.Response> pending;
      if (method == 'POST') {
        final payload = jsonEncode(body);
        pending = client == null
            ? http.post(uri, headers: headers, body: payload)
            : client.post(uri, headers: headers, body: payload);
      } else {
        pending = client == null
            ? http.get(uri, headers: headers)
            : client.get(uri, headers: headers);
      }
      final response = await pending.timeout(timeout);

      // access 只有 15 分钟：过期 / 被撤销时静默续期，再把本次请求重放一次。
      if (response.statusCode == 401 && useSessionToken && allowRefresh) {
        _debugLog('$method $path → HTTP 401，尝试续期');
        if (await refreshTokens()) {
          return _sendRaw(method, path,
              body: body,
              query: query,
              withDeviceToken: withDeviceToken,
              requireLogin: requireLogin,
              useSessionToken: true,
              allowRefresh: false,
              allowDeviceRefresh: allowDeviceRefresh);
        }
        _debugLog('$method $path → HTTP 401，续期失败');
        return null;
      }

      // 设备令牌失效（换设备后被归档会撤销令牌 / 服务端清过令牌）：
      // 用同一把设备密钥重新登记一次换新令牌，再把本次请求重放一遍。
      // 只重放一次，register 自身不带设备令牌，不会递归。
      if (response.statusCode == 401 &&
          withDeviceToken &&
          !useSessionToken &&
          allowDeviceRefresh) {
        _debugLog('$method $path → HTTP 401，重新登记设备令牌');
        if (await refreshDeviceToken()) {
          return _sendRaw(method, path,
              body: body,
              query: query,
              withDeviceToken: true,
              requireLogin: requireLogin,
              useSessionToken: false,
              allowRefresh: allowRefresh,
              allowDeviceRefresh: false);
        }
        _debugLog('$method $path → HTTP 401，重新登记失败');
        return null;
      }

      return response;
    } catch (e) {
      // 静默：控制端只是"锦上添花"，任何失败都不该影响主流程。
      _debugLog('$method $path 失败：$e');
      return null;
    }
  }

  /// 续期单飞：refresh token 会被服务端轮换，并发续期会让后到的一路拿着
  /// 已作废的旧令牌再换一次，直接 401。共享同一个 Future，只发一次请求。
  static Future<bool>? _refreshing;

  /// 用本地 refresh token 换一对新令牌并落盘。
  ///
  /// 失败（无 refresh / 已过期 / 已撤销 / 网络异常）返回 false，调用方按无会话降级。
  static Future<bool> refreshTokens() {
    final inflight = _refreshing;
    if (inflight != null) return inflight;
    final fut = _refreshOnce().whenComplete(() {
      _refreshing = null;
    });
    _refreshing = fut;
    return fut;
  }

  static Future<bool> _refreshOnce() async {
    try {
      final refresh = await DeviceIdentity.loadRefreshToken();
      if (refresh == null || refresh.isEmpty) return false;
      final res = await _send(
        'POST',
        ControlConfig.pathRefresh,
        body: {'refresh_token': refresh},
        withDeviceToken: false,
        requireLogin: false,
        allowRefresh: false,
      );
      final access = res?['access_token']?.toString();
      final next = res?['refresh_token']?.toString();
      if (access == null || access.isEmpty || next == null || next.isEmpty) {
        return false;
      }
      await DeviceIdentity.saveSession(access, next);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 设备登记单飞：并发调用共享同一次注册请求。
  static Future<String?>? _registering;

  /// 用本机设备身份登记，返回设备令牌（成功后落盘）。
  ///
  /// 幂等：服务端按 installation_id 认设备；归档过的设备会被复活，
  /// 密钥对换了则撤销旧令牌，所以「重新登记」同时充当换设备后的自救。
  static Future<String?> registerDevice() {
    final inflight = _registering;
    if (inflight != null) return inflight;
    final fut = _registerOnce().whenComplete(() {
      _registering = null;
    });
    _registering = fut;
    return fut;
  }

  static Future<String?> _registerOnce() async {
    if (!ControlConfig.enabled) return null;
    try {
      final identity = await DeviceIdentity.load();
      final info = await PackageInfo.fromPlatform();
      final createdAt = _isoTimestamp();
      final appVersion = '${info.version}+${info.buildNumber}';
      // 平台标识同时进签名与请求体，两者必须一致（服务端按签名校验）。
      final platformId = ControlConfig.currentPlatform;

      final signature = identity.signLines([
        ControlConfig.deviceSignPrefix,
        identity.installationId,
        identity.publicKeyEncoded,
        platformId,
        appVersion,
        createdAt,
      ]);

      final res = await _send(
        'POST',
        ControlConfig.pathDeviceRegister,
        body: {
          'installation_id': identity.installationId,
          'public_key': identity.publicKeyEncoded,
          'platform': platformId,
          'app_version': appVersion,
          'created_at': createdAt,
          'signature': signature,
        },
        withDeviceToken: false,
        requireLogin: false,
        allowDeviceRefresh: false,
      );
      final token = res?['token']?.toString();
      if (token == null || token.isEmpty) return null;
      await DeviceIdentity.saveToken(token);
      final serial = res?['device_serial']?.toString();
      if (serial != null && serial.isNotEmpty) {
        await DeviceIdentity.saveSerial(serial);
      }
      return token;
    } catch (_) {
      // 登记失败保持静默：这是后台路径，不该弹任何提示。
      return null;
    }
  }

  /// 刷新设备令牌单飞：并发失效只重新登记一次。
  static Future<bool>? _refreshingDevice;

  /// 丢掉旧设备令牌，重新登记换一张新的（网页版「快速重新登录」）。
  ///
  /// 换设备 / 被归档 / 服务端清过令牌时，旧令牌一律 401；设备密钥还在本机，
  /// 所以不用重新登录统一认证，重新登记就能继续用控制端功能。
  static Future<bool> refreshDeviceToken() {
    final inflight = _refreshingDevice;
    if (inflight != null) return inflight;
    final fut = _refreshDeviceOnce().whenComplete(() {
      _refreshingDevice = null;
    });
    _refreshingDevice = fut;
    return fut;
  }

  static Future<bool> _refreshDeviceOnce() async {
    try {
      await DeviceIdentity.clearToken();
      final token = await registerDevice();
      return token != null && token.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// 带时区偏移的 ISO 时间串（服务端要求签名时间在 ±5 分钟内）。
  ///
  /// 与 `ControlService.isoTimestamp()` 同格式；这里单独实现是为了不让
  /// `control_api` 反向依赖 `control_service`（会形成 import 环）。
  static String _isoTimestamp() {
    final now = DateTime.now();
    final offset = now.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final abs = offset.abs();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${now.year.toString().padLeft(4, '0')}-${two(now.month)}-${two(now.day)}'
        'T${two(now.hour)}:${two(now.minute)}:${two(now.second)}'
        '$sign${two(abs.inHours)}:${two(abs.inMinutes % 60)}';
  }

  static void _debugLog(String message) {
    if (kDebugMode) debugPrint('[control] $message');
  }
}
