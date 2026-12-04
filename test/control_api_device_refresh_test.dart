import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/constants/control_config.dart';
import 'package:xiyuan_pocket/services/control_api.dart';
import 'package:xiyuan_pocket/services/device_identity.dart';

/// 设备令牌失效后的「快速重新登录」回归测试。
///
/// 网页版会被同一台机器上的多个浏览器 / 多次换机反复登记，旧设备被归档后
/// 服务端会撤销它的令牌（`require_device` 回 401 `invalid_device_token`）。
/// 这条自救路径必须做到：**不麻烦用户重新登录统一认证，自己换一张新令牌**。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  /// 内存版安全存储：够 flutter_secure_storage 的这几个方法用。
  late Map<String, String> store;

  setUp(() {
    store = <String, String>{'control_device_token': 'tok-old'};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureChannel, (call) async {
      final args = (call.arguments as Map?)?.cast<String, dynamic>() ?? {};
      final key = args['key'] as String?;
      switch (call.method) {
        case 'readAll':
          return Map<String, String>.from(store);
        case 'read':
          return key == null ? null : store[key];
        case 'write':
          if (key != null) store[key] = args['value'] as String? ?? '';
          return null;
        case 'delete':
          if (key != null) store.remove(key);
          return null;
        case 'containsKey':
          return key != null && store.containsKey(key);
        default:
          return null;
      }
    });
    SharedPreferences.setMockInitialValues({
      'user_username': 'tester',
      // 免去读密码，避免单测依赖安全存储里的密文。
      'user_remember_password': false,
    });
    // 登记请求要带 App 版本号，走的是平台通道，单测里得喂一份。
    PackageInfo.setMockInitialValues(
      appName: 'xiyuan_pocket',
      packageName: 'xiyuan_pocket',
      version: '1.0.10',
      buildNumber: '69',
      buildSignature: '',
      installerStore: null,
    );
  });

  tearDown(() {
    ControlApi.debugClient = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureChannel, null);
  });

  /// 假控制端：按顺序回放状态码与响应体，并记录每次请求。
  group('设备令牌失效自救', () {
    test('401 后自动重新登记换新令牌，并把原请求重放一次', () async {
      final log = <http.Request>[];
      ControlApi.debugClient = _FakeClient(log, [
        _Reply(401, {'error': {'code': 'invalid_device_token', 'message': '设备令牌无效'}}),
        _Reply(200, {'token': 'tok-new', 'device_serial': 'SN-999'}),
        _Reply(200, {'ok': true, 'items': <Object>[]}),
      ]);

      final res = await ControlApi.getJson(ControlConfig.pathMessages);

      expect(res, isNotNull);
      expect(res!['ok'], isTrue);
      expect(log.length, 3, reason: '原请求 + 登记 + 重放');
      expect(log[0].headers['Authorization'], 'Device tok-old');
      // 登记请求不带设备令牌，但要带完整签名材料。
      expect(log[1].url.path, ControlConfig.pathDeviceRegister);
      expect(log[1].headers.containsKey('Authorization'), isFalse);
      final body = jsonDecode(log[1].body) as Map<String, dynamic>;
      expect(body['installation_id'], isNotEmpty);
      expect(body['public_key'], isNotEmpty);
      expect(body['platform'], ControlConfig.currentPlatform);
      expect(body['signature'], isNotEmpty);
      // 重放必须换成新令牌。
      expect(log[2].headers['Authorization'], 'Device tok-new');
      expect(await DeviceIdentity.loadToken(), 'tok-new');
      expect(await DeviceIdentity.loadSerial(), 'SN-999');
    });

    test('重新登记失败时返回 null，且不无限重试（总共 2 次请求）', () async {
      final log = <http.Request>[];
      ControlApi.debugClient = _FakeClient(log, [
        _Reply(401, {'error': {'code': 'invalid_device_token', 'message': '设备令牌无效'}}),
        _Reply(500, {'error': {'code': 'internal', 'message': '服务器错误'}}),
      ]);

      final res = await ControlApi.getJson(ControlConfig.pathMessages);

      expect(res, isNull);
      expect(log.length, 2);
      expect(log[1].url.path, ControlConfig.pathDeviceRegister);
    });

    test('refreshDeviceToken 直接用本机设备密钥换新令牌', () async {
      final log = <http.Request>[];
      ControlApi.debugClient = _FakeClient(log, [
        _Reply(200, {'token': 'tok-fresh', 'device_serial': 'SN-1'}),
      ]);

      expect(await ControlApi.refreshDeviceToken(), isTrue);
      expect(log.length, 1);
      expect(await DeviceIdentity.loadToken(), 'tok-fresh');
    });

    test('已登录但服务端持续 401 时，refreshDeviceToken 返回 false', () async {
      ControlApi.debugClient = _FakeClient(<http.Request>[], [
        _Reply(401, {'error': {'code': 'invalid_signature', 'message': '签名无效'}}),
      ]);

      expect(await ControlApi.refreshDeviceToken(), isFalse);
      expect(await DeviceIdentity.loadToken(), isNull);
    });
  });
}

class _Reply {
  _Reply(this.status, this.body);

  final int status;
  final Object body;
}

class _FakeClient extends http.BaseClient {
  _FakeClient(this.log, this.replies);

  final List<http.Request> log;
  final List<_Reply> replies;
  int _cursor = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final recorded = http.Request(request.method, request.url)
      ..headers.addAll(request.headers);
    if (request is http.Request) {
      recorded.body = request.body;
    }
    log.add(recorded);

    final reply = replies[_cursor < replies.length ? _cursor : replies.length - 1];
    _cursor++;
    final bytes = utf8.encode(jsonEncode(reply.body));
    return http.StreamedResponse(
      Stream<List<int>>.value(bytes),
      reply.status,
      headers: const {'content-type': 'application/json'},
      request: request,
    );
  }
}
