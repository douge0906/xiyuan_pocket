import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:xiyuan_pocket/services/cainiao/cainiao_login.dart';

void main() {
  test('verifySms 手动跟随 302 并收齐每一跳 Set-Cookie', () async {
    final client = MockClient.streaming((req, bodyStream) async {
      final path = req.url.path;
      if (path.contains('login.htm')) {
        return http.StreamedResponse(
          Stream.value(utf8.encode(
              '<html>"csrfId":"0123456789abcdef0123456789abcdef"</html>')),
          200,
          headers: {
            'content-type': 'text/html',
            'set-cookie': 't=1; path=/',
          },
        );
      }
      if (path.contains('sendSms.do')) {
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"smsToken":"tok123"}')),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path.contains('login.do')) {
        return http.StreamedResponse(const Stream.empty(), 302, headers: {
          'location': 'https://login.m.taobao.com/havanaone/login/next.htm',
          'set-cookie': 'unb=123456; path=/',
        });
      }
      if (path.contains('next.htm')) {
        return http.StreamedResponse(
            Stream.value(utf8.encode('<html>ok</html>')), 200, headers: {
          'content-type': 'text/html',
          'set-cookie': 'cookie2=deadbeef; path=/',
        });
      }
      return http.StreamedResponse(const Stream.empty(), 404);
    });

    final login = CainiaoLoginClient(httpClient: client);
    expect(await login.sendSms('13800000000'), isNull);
    expect(await login.verifySms('13800000000', '1234'), isNull);
    expect(login.cookies['unb'], '123456');
    expect(login.cookies['cookie2'], 'deadbeef');
    expect(login.hasSession, isTrue);
    final result = await login.continueAfterVerify(login.lastLoginBody);
    expect(result.stage, CainiaoLoginStage.done);
  });

  test('POST 直接跳到多账号选择页时能解析出账号', () async {
    final client = MockClient.streaming((req, bodyStream) async {
      final path = req.url.path;
      if (path.contains('login.htm')) {
        return http.StreamedResponse(
          Stream.value(utf8.encode(
              '<html>"csrfId":"0123456789abcdef0123456789abcdef"</html>')),
          200,
        );
      }
      if (path.contains('sendSms.do')) {
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"smsToken":"tok123"}')), 200);
      }
      if (path.contains('login.do')) {
        return http.StreamedResponse(const Stream.empty(), 302, headers: {
          'location':
              'https://login.m.taobao.com/havanaone/multiAccountSelect.htm',
        });
      }
      if (path.contains('multiAccountSelect')) {
        return http.StreamedResponse(
            Stream.value(utf8.encode(
                '<script>var viewData={"returnUrl":"https://login.m.taobao.com/continue.htm?x=1"};'
                'var account={"uniqId":"u1","taobaoNick":"nick"};</script>')),
            200);
      }
      return http.StreamedResponse(const Stream.empty(), 404);
    });
    final login = CainiaoLoginClient(httpClient: client);
    await login.sendSms('13800000000');
    expect(await login.verifySms('13800000000', '1234'), isNull);
    final result = await login.continueAfterVerify(login.lastLoginBody);
    expect(result.stage, CainiaoLoginStage.needSelect);
    expect(result.accounts, hasLength(1));
    expect(result.accounts.first.nick, 'nick');
  });
}
