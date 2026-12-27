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
            Stream.value(utf8.encode('<html>ok</html>')), 200,
            headers: {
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

  group('短信登录与跳转兼容', () {
    const phone = '10000000000';
    const complete = {'set-cookie': 'cookie2=test; Path=/, unb=sample; Path=/'};
    CainiaoLoginClient makeClient(http.Response Function(http.Request) handler,
        {http.Response? sent}) {
      final client = CainiaoLoginClient(httpClient: MockClient((r) async {
        if (r.url.path.endsWith('/login.htm')) {
          return http.Response('{"csrfId":"abcdef"}', 200,
              headers: {'set-cookie': 'step=start; Path=/'});
        }
        if (r.url.path.endsWith('/sendSms.do')) {
          return sent ?? http.Response('{"smsToken":"example"}', 200);
        }
        return handler(r);
      }));
      addTearDown(client.dispose);
      return client;
    }

    test('布尔 hasError 和发码时更新的会话均被保留', () async {
      String? cookie;
      String? token;
      final login = makeClient((r) {
        cookie = r.headers['cookie'];
        token = r.bodyFields['smsToken'];
        return http.Response('{"content":{"data":{"hasError":false}}}', 200,
            headers: complete);
      },
          sent: http.Response(r'{"smsToken":"a\u002bb\/c"}', 200,
              headers: {'set-cookie': 'step=sent; Path=/'}));
      expect(await login.sendSms(phone), isNull);
      expect(await login.verifySms(phone, '1234'), isNull);
      expect(cookie, 'step=sent');
      expect(token, 'a+b/c');
      expect((await login.continueAfterVerify(login.lastLoginBody)).ok, isTrue);
    });

    test('协议相对跳转、相对选账号回调和转义查询参数使用正确的起始页', () async {
      final seen = <Uri>[];
      final login = makeClient((r) {
        seen.add(r.url);
        if (r.method == 'POST') {
          return http.Response(
              r'{"hasError":"false","redirectUrl":"\/\/login.m.taobao.com\/flow\/multiAccountSelect.htm?x=1\u0026y=2"}',
              200);
        }
        if (r.url.path.endsWith('/multiAccountSelect.htm')) {
          return http.Response(
              '<script>var viewData={"returnUrl":"continue.htm?k=a&amp;b=z","accounts":[{"uniqId":"a+b","taobaoNick":"Example"}]};</script>',
              200);
        }
        return http.Response('ok', 200, headers: complete);
      });
      expect(await login.sendSms(phone), isNull);
      expect(await login.verifySms(phone, '1234'), isNull);
      final choice = await login.continueAfterVerify(login.lastLoginBody);
      expect(choice.stage, CainiaoLoginStage.needSelect);
      expect(
          (await login.selectAccount(
                  login.selectReturnUrl, choice.accounts.single.uniqId))
              .ok,
          isTrue);
      expect(seen[1].queryParameters, {'x': '1', 'y': '2'});
      expect(seen.last.path, '/flow/continue.htm');
      expect(seen.last.queryParameters, {'k': 'a', 'b': 'z', 'uniqId': 'a+b'});
      expect(seen.every(CainiaoLoginClient.trustedLoginUri), isTrue);
    });

    test('缺少结果标记但明确给出下一跳时继续，缺少会话时不能当作登录成功', () async {
      final login = makeClient((r) => r.method == 'POST'
          ? http.Response('{"redirectUrl":"/finish"}', 200)
          : http.Response('ok', 200));
      await login.sendSms(phone);
      expect(await login.verifySms(phone, '1234'), isNull);
      expect(
          (await login.continueAfterVerify(login.lastLoginBody)).ok, isFalse);
      expect(login.hasSession, isFalse);
    });

    test('明确拒绝的结果不能被看似成功的字段或跳转掩盖', () async {
      var posts = 0;
      final login = makeClient((r) {
        posts++;
        return http.Response(
            '{"hasError":true,"loginResult":"success","redirectUrl":"/finish"}',
            200);
      });
      await login.sendSms(phone);
      expect(await login.verifySms(phone, '1234'), isNotNull);
      expect(posts, 1);
      expect(login.hasSession, isFalse);
    });

    test('中间重定向提示需要人工验证时交给验证页，不自动访问或误判完成', () async {
      final seen = <Uri>[];
      final login = makeClient((r) {
        seen.add(r.url);
        if (r.method == 'POST') {
          return http.Response(
              '{"hasError":"false","redirectUrl":"https://login.m.taobao.com/next"}',
              200);
        }
        return http.Response('', 302, headers: {
          'location': 'https://passport.taobao.com/iv/verify_modes.htm'
        });
      });
      await login.sendSms(phone);
      expect(await login.verifySms(phone, '1234'), isNull);
      final result = await login.continueAfterVerify(login.lastLoginBody);
      expect(result.stage, CainiaoLoginStage.riskCheck);
      expect(result.riskUrl, 'https://passport.taobao.com/iv/verify_modes.htm');
      expect(seen.length, 2);
    });

    test('未知响应不归咎于验证码，也不展示网页或任意服务端文本', () async {
      final login = makeClient(
          (r) => http.Response('<html>unknown test page</html>', 200));
      await login.sendSms(phone);
      final error = await login.verifySms(phone, '1234');
      expect(error, '无法识别淘宝登录结果，请改用网页登录');
      expect(login.hasSession, isFalse);
    });

    test('网页登录不拼接旧短信流程或两次读取的残缺结果', () async {
      final login = makeClient((r) => http.Response(
            '{"hasError":false}',
            200,
            headers: {'set-cookie': 'unb=old; Path=/'},
          ));
      await login.sendSms(phone);
      await login.verifySms(phone, '1234');
      expect(login.acceptWebSession(['cookie2=partial']), isFalse);
      expect(login.acceptWebSession(['unb=new']), isFalse);
      expect(login.acceptWebSession(['cookie2=web; unb=new']), isTrue);
      expect(login.cookies, {'cookie2': 'web', 'unb': 'new'});
      expect(await login.verifySms(phone, '1234'), '请先获取验证码');
    });

    test('不向站外、明文或带用户信息的跳转地址发请求', () async {
      for (final url in [
        'https://login.taobao.com.invalid/',
        'http://login.taobao.com/',
        'https://user@login.taobao.com/',
        '//other.invalid/'
      ]) {
        var count = 0;
        final login = makeClient((r) {
          count++;
          return http.Response('', 302, headers: {'location': url});
        });
        await login.sendSms(phone);
        await expectLater(login.verifySms(phone, '1234'),
            throwsA(isA<CainiaoLoginException>()));
        expect(count, 1);
      }
    });

    test('明确错误、服务错误和网络异常展示不同的本地提示', () async {
      final login = makeClient((r) => http.Response.bytes(
          utf8.encode('{"hasError":true,"titleMsg":"验证码已过期，隐藏其他信息"}'), 200));
      await login.sendSms(phone);
      expect(await login.verifySms(phone, '1234'), '验证码错误或已过期，请核对最新短信');
      final unavailable =
          makeClient((r) => http.Response('not available', 503));
      await unavailable.sendSms(phone);
      await expectLater(
          unavailable.verifySms(phone, '1234'),
          throwsA(isA<CainiaoLoginException>()
              .having((e) => e.message, 'message', '淘宝登录服务暂时不可用，请稍后重试')));
      expect(
          CainiaoLoginClient.failureMessage(
              http.ClientException('do not echo')),
          '网络连接失败，请稍后重试');
    });
  });
}
