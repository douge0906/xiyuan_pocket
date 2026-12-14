import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/services/campus/jwgl_client.dart'
    show CampusException;
import 'package:xiyuan_pocket/services/campus/web_campus_auth.dart';
import 'package:xiyuan_pocket/services/campus/web_campus_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late WebCampusAuth auth;
  late SharedPreferences prefs;
  final calls = <String>[];
  final failed = throwsA(isA<CampusException>());
  http.Response reply(Map<String, dynamic> data, [int status = 200]) =>
      http.Response(jsonEncode(data), status);

  void mock(FutureOr<http.Response> Function(String) respond) {
    WebCampusProxy.debugClient = MockClient((request) async {
      final path = request.url.pathSegments.last;
      calls.add(path);
      return respond(path);
    });
  }

  setUp(() async {
    calls.clear();
    SharedPreferences.setMockInitialValues({
      'web_campus_sid': 'first',
      'web_campus_sid_user': 'demo',
      'web_campus_sid_at': DateTime.now().toIso8601String(),
    });
    prefs = await SharedPreferences.getInstance();
    auth = WebCampusAuth();
    mock((_) => reply({'ok': true}));
  });
  tearDown(() => WebCampusProxy.debugClient = null);

  test('刷新页面后多个并发查询只探活一次，无需保存密码', () async {
    final ids = await Future.wait(List.generate(
        4, (_) => auth.query('demo', '', (s) async => s.sessionId)));
    expect(ids, everyElement('first'));
    expect(calls, ['ping']);
  });

  test('恢复过程中拒绝混用账号，恢复后也不能借用会话', () async {
    final first = auth.query('demo', '', (s) async => s.sessionId);
    Future<String> other() => auth.query('other', '', (s) async => s.sessionId);
    await expectLater(other(), failed);
    expect(await first, 'first');
    await expectLater(other(), failed);
    expect(calls, ['ping']);
  });

  test('网络不可达和异常响应不抹掉会话或触发自动重登', () async {
    for (final code in [503, 200]) {
      mock((_) => reply({}, code));
      await expectLater(
          auth.query('demo', 'sample', (s) async => s.sessionId),
          throwsA(isA<CampusException>()
              .having((e) => e.needRelogin, 'needRelogin', false)));
      expect(prefs.getString('web_campus_sid'), 'first');
    }
    expect(calls, ['ping', 'ping']);
  });

  test('明确过期后先续期，续期失败也只重登一次', () async {
    mock((p) => p == 'start'
        ? reply({'ok': true, 'session_id': 'second'})
        : reply({}, 401));
    expect(
        await auth.query('demo', 'sample', (s) async => s.sessionId), 'second');
    expect(calls, ['ping', 'refresh', 'start']);
    expect(prefs.getString('web_campus_sid'), 'second');
  });

  test('验证码取消后不能补交，待验证会话被释放，不替换先前账号', () async {
    mock((_) => reply({'session_id': 'second', 'captcha_b64': 'AA=='}));
    expect((await auth.begin('other', 'sample')).loggedIn, isFalse);
    auth.cancelPending();
    await expectLater(auth.submit('1234'), failed);
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['start', 'logout']);
    expect(prefs.getString('web_campus_sid_user'), 'demo');
  });

  test('非成功的开始或提交响应不能视为登录完成', () async {
    mock((_) => reply({'ok': false, 'session_id': 'second'}));
    await expectLater(auth.begin('other', 'sample'), failed);
    mock((p) => p == 'start'
        ? reply({'session_id': 'second', 'captcha_b64': 'AA=='})
        : reply({'ok': false}));
    await auth.begin('other', 'sample');
    await expectLater(auth.submit('1234'), failed);
    expect(prefs.getString('web_campus_sid'), 'first');
  });

  test('退出后不交付迟到的数据', () async {
    final ready = Completer<void>();
    final result = Completer<String>();
    final response = auth.query('demo', '', (s) {
      ready.complete();
      return result.future;
    });
    await ready.future;
    auth.clear();
    result.complete('late');
    await expectLater(response, failed);
    expect(prefs.getString('web_campus_sid'), isNull);
  });

  test('先退出再收到登录响应，不恢复登录', () async {
    final response = Completer<http.Response>();
    mock((p) => p == 'start' ? response.future : reply({'ok': true}));
    final future = auth.begin('other', 'sample');
    auth.clear();
    response.complete(reply({'ok': true, 'session_id': 'late'}));
    await expectLater(future, failed);
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['start', 'logout']);
    expect(prefs.getString('web_campus_sid_user'), isNull);
  });
}
