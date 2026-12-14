import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/services/control_api.dart';
import 'package:xiyuan_pocket/services/control_service.dart';
import 'package:xiyuan_pocket/services/device_identity.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'user_username': 'sample'});
    FlutterSecureStorage.setMockInitialValues({});
    await DeviceIdentity.saveToken('test-device');
    await DeviceIdentity.saveSession('old', 'test-refresh', expiresIn: 60);
  });
  tearDown(() {
    ControlApi.recoverSession = null;
    ControlApi.recoverDeviceToken = null;
  });
  test('本机保存默认开启且保留主动取消', () async {
    expect((await StorageService.loadUserConfig()).rememberPassword, isTrue);
    await StorageService.saveUserConfig(const UserConfig(
        username: 'sample', rememberPassword: false, password: 'sample'));
    final saved = await StorageService.loadUserConfig();
    expect(saved.rememberPassword, isFalse);
    expect(saved.password, isEmpty);
  });
  test('临期检查合并并发请求，轮换一次后有效期内不再刷新', () async {
    var calls = 0;
    await http.runWithClient(() async {
      await Future.wait(List.generate(
          4, (_) => ControlService.maintainWebSession(force: true)));
      await ControlService.maintainWebSession(force: true);
    },
        () => MockClient((r) async {
              if (!r.url.path.endsWith('refresh')) {
                return http.Response('{}', 200);
              }
              calls++;
              return http.Response(
                  jsonEncode({
                    'access_token': 'next',
                    'refresh_token': 'next-r',
                    'expires_in': 900
                  }),
                  200);
            }));
    expect(calls, 1);
    expect(await DeviceIdentity.loadAccessToken(), 'next');
    expect(await DeviceIdentity.sessionDue(), isFalse);
  });
  test('断网保留旧令牌，只有明确失效才重新认证', () async {
    var recovered = 0;
    ControlApi.recoverSession = () async {
      recovered++;
      return true;
    };
    for (final code in [503, 401]) {
      await http.runWithClient(ControlApi.refreshTokens,
          () => MockClient((_) async => http.Response('{}', code)));
      expect(recovered, code == 401 ? 1 : 0);
      expect(await DeviceIdentity.loadRefreshToken(), 'test-refresh');
    }
  });
  test('退出以后迟到的刷新结果不能恢复会话', () async {
    final pending = Completer<http.Response>();
    final started = Completer<void>();
    final f = http.runWithClient(
        ControlApi.refreshTokens,
        () => MockClient((r) {
              started.complete();
              return pending.future;
            }));
    await started.future;
    await DeviceIdentity.clearSession();
    pending.complete(
        http.Response('{"access_token":"late","refresh_token":"late-r"}', 200));
    expect(await f, isFalse);
    expect(await DeviceIdentity.loadAccessToken(), isNull);
    expect(await DeviceIdentity.loadRefreshToken(), isNull);
  });
}
