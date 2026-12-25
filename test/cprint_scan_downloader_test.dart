import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/services/campus/campus_session.dart';
import 'package:xiyuan_pocket/services/campus/cprint_models.dart';
import 'package:xiyuan_pocket/services/campus/cprint_scan_downloader.dart';

CampusBytesResponse _response(
  String contentType,
  List<int> bytes, {
  int statusCode = 200,
  String url = 'https://example.invalid/scan',
}) =>
    CampusBytesResponse(
      statusCode: statusCode,
      bytes: bytes,
      url: url,
      contentType: contentType,
    );

Matcher _throwsFailure(String message, {bool needReauth = false}) =>
    throwsA(isA<CprintDownloadFailure>()
        .having((e) => e.message, 'message', message)
        .having((e) => e.needReauth, 'needReauth', needReauth));

void _expectJsonError(
  String body,
  String message, {
  bool needReauth = false,
  String contentType = 'application/json',
  int statusCode = 200,
}) {
  final res = _response(contentType, utf8.encode(body), statusCode: statusCode);
  expect(
    () => CprintScanDownloader.validateResponse(res),
    _throwsFailure(message, needReauth: needReauth),
  );
}

void main() {
  group('扫描件下载 · 纯文本错误', () {
    test('HTTP 200 也要显示 UTF-8 中文错误', () {
      final res = _response(
        'text/plain; charset=utf-8',
        utf8.encode('Error,下载失败，请重试'),
      );
      expect(
        () => CprintScanDownloader.validateResponse(res),
        _throwsFailure('下载失败，请重试'),
      );
    });

    test('识别全角逗号分隔的错误', () {
      final res = _response('text/plain', utf8.encode('Error，文件不存在'));
      expect(
        () => CprintScanDownloader.validateResponse(res),
        _throwsFailure('文件不存在'),
      );
    });

    test('忽略 UTF-8 BOM', () {
      final res = _response('text/plain', [
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode('Error,已过期'),
      ]);
      expect(
        () => CprintScanDownloader.validateResponse(res),
        _throwsFailure('已过期'),
      );
    });

    test('消息里的 code 字样不会触发重新授权', () {
      final res = _response('text/plain', utf8.encode('Error,返回 "code":4'));
      expect(
        () => CprintScanDownloader.validateResponse(res),
        _throwsFailure('返回 "code":4'),
      );
    });

    for (final body in ['Error,', 'Error']) {
      test('「$body」没有错误说明时显示通用提示', () {
        final res = _response('text/plain', utf8.encode(body));
        expect(
          () => CprintScanDownloader.validateResponse(res),
          _throwsFailure('下载失败，请稍后重试'),
        );
      });
    }
  });

  group('扫描件下载 · 错误消息前的空白', () {
    for (final spaces in [20, 4000]) {
      final prefix = '\r\n${' ' * spaces}';

      test('换行和 $spaces 个空格后仍识别纯文本错误', () {
        final res = _response('text/plain', utf8.encode('${prefix}Error,下载失败'));
        expect(
          () => CprintScanDownloader.validateResponse(res),
          _throwsFailure('下载失败'),
        );
      });

      test('换行和 $spaces 个空格后仍识别 JSON 未登录错误', () {
        _expectJsonError(
          '$prefix{"code":4,"message":"未登录"}',
          '未登录',
          needReauth: true,
        );
      });
    }
  });

  group('扫描件下载 · 错误消息字符集', () {
    // 「下载失败，请重试」的 GB2312 字节。
    const gb2312Message = [
      0xCF,
      0xC2,
      0xD4,
      0xD8,
      0xCA,
      0xA7,
      0xB0,
      0xDC,
      0xA3,
      0xAC,
      0xC7,
      0xEB,
      0xD6,
      0xD8,
      0xCA,
      0xD4,
    ];

    for (final type in ['text/plain; charset=gb2312', 'text/plain']) {
      test('$type 中的 GB2312 字节显示通用提示', () {
        final res =
            _response(type, [...ascii.encode('Error,'), ...gb2312Message]);
        expect(
          () => CprintScanDownloader.validateResponse(res),
          _throwsFailure('下载失败，请稍后重试'),
        );
      });
    }

    test('GB2312 消息无法解码时仍保留 JSON 重新授权要求', () {
      final res = _response('application/json; charset=gb2312', [
        ...ascii.encode('{"code":4,"message":"'),
        ...gb2312Message,
        ...ascii.encode('"}'),
      ]);
      expect(
        () => CprintScanDownloader.validateResponse(res),
        _throwsFailure('下载失败，请稍后重试', needReauth: true),
      );
    });

    test('声明 GBK 时不展示碰巧可按 UTF-8 解码的中文', () {
      final res = _response('text/plain; charset=gbk', utf8.encode('Error,中'));
      expect(
        () => CprintScanDownloader.validateResponse(res),
        _throwsFailure('下载失败，请稍后重试'),
      );
    });

    test('声明 GB2312 时保留纯 ASCII 消息', () {
      final res = _response(
        'text/plain; charset=gb2312',
        ascii.encode('Error,File expired'),
      );
      expect(
        () => CprintScanDownloader.validateResponse(res),
        _throwsFailure('File expired'),
      );
    });

    test('声明 GBK 时保留纯 ASCII JSON 中的 Unicode 转义消息', () {
      _expectJsonError(
        r'{"code":4,"message":"\u4e2d"}',
        '中',
        contentType: 'application/json; Charset = "GBK"',
        needReauth: true,
      );
    });

    test('声明 GBK 时不展示 JSON 原始字节中的中文', () {
      _expectJsonError(
        '{"code":4,"message":"中"}',
        '下载失败，请稍后重试',
        contentType: 'application/json; Charset = "GBK"',
        needReauth: true,
      );
    });

    test('其他字段含非 ASCII 字节时仍保留纯 ASCII 消息', () {
      _expectJsonError(
        '{"code":4,"message":"Session expired","detail":"中"}',
        'Session expired',
        contentType: 'application/json; charset=gbk',
        needReauth: true,
      );
    });

    test('纯 ASCII JSON 转义还原出替换字符时仍显示通用提示', () {
      _expectJsonError(
        r'{"code":4,"message":"\uFFFD"}',
        '下载失败，请稍后重试',
        contentType: 'application/json; Charset = "GBK"',
        needReauth: true,
      );
    });

    test('字符集参数引号未闭合时仍能读取站点错误和授权码', () {
      _expectJsonError(
        '{"code":4,"message":"Session expired"}',
        'Session expired',
        contentType: 'application/json; charset="gbk',
        needReauth: true,
      );
    });

    for (final charset in ['', '"UTF-8"', 'utf8', 'US-ASCII', 'ascii']) {
      test('charset=$charset 时保留有效的 UTF-8 消息', () {
        _expectJsonError(
          '{"code":9,"message":"文件不存在"}',
          '文件不存在',
          contentType: 'application/json; charset=$charset',
        );
      });
    }
  });

  group('扫描件下载 · JSON 错误', () {
    test('带 charset 的响应保留中文并提示重新登录', () {
      _expectJsonError(
        '{"code":4,"message":"登录已过期，请重新登录"}',
        '登录已过期，请重新登录',
        contentType: 'application/json; charset=utf-8',
        needReauth: true,
      );
    });

    test('还原 Unicode 转义', () {
      _expectJsonError(
        r'{"code":4,"message":"\u767b\u5f55\u5df2\u8fc7\u671f"}',
        '登录已过期',
        needReauth: true,
      );
    });

    test('还原转义引号并去掉消息两端空白', () {
      _expectJsonError(
        r'{"code":9,"message":"  文件 \"示例\" 已删除  "}',
        '文件 "示例" 已删除',
      );
    });

    test('保留前 200 字节以外的完整中文消息', () {
      final body = jsonEncode({
        'code': 9,
        'padding': 'x' * 180,
        'message': '扫描件生成失败，请重试',
      });
      _expectJsonError(body, '扫描件生成失败，请重试');
    });

    for (final code in ['4', '"4"', '" 4 "']) {
      test('code 为 $code 时需要重新授权', () {
        _expectJsonError(
          '{"code":$code,"message":"未登录"}',
          '未登录',
          needReauth: true,
        );
      });
    }

    for (final (code, message) in [
      (404, '扫描件不存在'),
      (400, '参数错误'),
      (42, '任务异常'),
    ]) {
      test('code 为 $code 时无需重新授权', () {
        _expectJsonError('{"code":$code,"message":"$message"}', message);
      });
    }

    test('只读取顶层错误码和消息', () {
      _expectJsonError(
        '{"detail":{"code":4,"message":"未登录"},"code":9,"message":"服务异常"}',
        '服务异常',
      );
    });

    test('消息为空时显示通用提示', () {
      _expectJsonError('{"code":9,"message":""}', '下载失败，请稍后重试');
    });

    test('消息不是字符串时保留重新授权要求', () {
      _expectJsonError(
        '{"code":4,"message":42}',
        '下载失败，请稍后重试',
        needReauth: true,
      );
    });

    test('识别 msg 字段', () {
      _expectJsonError('{"code":9,"msg":"服务繁忙"}', '服务繁忙');
    });

    test('识别 Message 字段', () {
      _expectJsonError(
        '{"code":9,"Message":"An error has occurred."}',
        'An error has occurred.',
      );
    });
  });

  group('扫描件下载 · 截断或格式错误的 JSON', () {
    test('缺少右花括号时仍识别 code 4', () {
      _expectJsonError(
        '{"code": 4, "message": "未登录"',
        '未登录',
        needReauth: true,
      );
    });

    for (final code in [404, 400, 42]) {
      test('缺少右花括号时不会把 $code 误判为未登录', () {
        _expectJsonError('{"code": $code, "message": "不存在"', '不存在');
      });
    }

    test('截断在中文字符内时保留前面的 msg 和字符串错误码', () {
      final body = jsonEncode({
        'code': '4',
        'msg': '会话失效',
        'padding': '文' * 1500,
      });
      _expectJsonError(body, '会话失效', needReauth: true);
    });

    test('还原完整 Message 字段内的转义', () {
      _expectJsonError(
        r'{"code":9, "Message":"  文件 \"\u7532\" 不存在  ",',
        '文件 "甲" 不存在',
      );
    });

    test('无法解码的消息使用通用提示，保留错误码', () {
      _expectJsonError(
        r'{"code":4,"message":"\q"}',
        '下载失败，请稍后重试',
        needReauth: true,
      );
    });

    test('消息在引号内被截断时使用通用提示', () {
      _expectJsonError('{"code":9,"message":"未完', '下载失败，请稍后重试');
    });

    test('不读取 4096 字节以外的错误码和消息', () {
      final body = jsonEncode({
        'padding': 'x' * 4096,
        'code': 4,
        'message': '未登录',
      });
      _expectJsonError(body, '下载失败，请稍后重试');
    });
  });

  group('扫描件下载 · HTTP 状态与文件内容', () {
    for (final type in ['text/html', 'application/pdf']) {
      test('HTTP 200 跳转到登录页时即使返回 $type 也要求重新授权', () {
        final res = _response(
          type,
          utf8.encode('<html>Sign in</html>'),
          url: 'https://example.invalid/cas/login',
        );
        expect(
          () => CprintScanDownloader.validateResponse(res),
          _throwsFailure('登录状态已失效，请重新授权', needReauth: true),
        );
      });
    }

    test('登录地址忽略大小写，优先于 JSON 错误和 HTTP 状态码', () {
      final res = _response(
        'application/json',
        utf8.encode('{"code":9,"message":"服务繁忙"}'),
        statusCode: 401,
        url: 'https://example.invalid/cas/LoGiN',
      );
      expect(
        () => CprintScanDownloader.validateResponse(res),
        _throwsFailure('登录状态已失效，请重新授权', needReauth: true),
      );
    });

    test('HTTP 200 网关维护页不能当作扫描件保存', () {
      final res = _response(
        'text/html; charset=utf-8',
        utf8.encode('<html>系统维护中</html>'),
      );
      expect(
        () => CprintScanDownloader.validateResponse(res),
        _throwsFailure('下载失败，请稍后重试'),
      );
    });

    test('非成功响应没有站点错误时显示 HTTP 状态码', () {
      final res = _response(
        'text/html',
        utf8.encode('<html>Bad Gateway</html>'),
        statusCode: 502,
      );
      expect(
        () => CprintScanDownloader.validateResponse(res),
        _throwsFailure('下载失败（HTTP 502）'),
      );
    });

    test('非成功响应优先显示站点错误并保留重新授权要求', () {
      _expectJsonError(
        '{"code":4,"message":"会话失效"}',
        '会话失效',
        statusCode: 401,
        needReauth: true,
      );
    });

    test('HTTP 200 空文件提示重试', () {
      final res = _response('application/pdf', []);
      expect(
        () => CprintScanDownloader.validateResponse(res),
        _throwsFailure('下载到的文件是空的，请稍后重试'),
      );
    });

    for (final prefix in ['Error,', '{']) {
      test('PDF 字节以 $prefix 开头也正常放行', () {
        final res =
            _response('application/pdf', [...utf8.encode(prefix), 0xFF]);
        expect(
            () => CprintScanDownloader.validateResponse(res), returnsNormally);
      });
    }

    test('正常的纯文本文件直接放行', () {
      final res = _response('text/plain', utf8.encode('扫描件文字内容'));
      expect(() => CprintScanDownloader.validateResponse(res), returnsNormally);
    });
  });

  group('扫描件下载 · 请求前检查', () {
    CprintScanItem item(String jobId, {int status = 0}) => CprintScanItem(
          jobId: jobId,
          displayName: '示例.pdf',
          fileSize: 128,
          submitDate: '2026.01.01',
          submitTime: '12:00:00',
          status: status,
        );

    test('缺少文件编号时拒绝下载', () async {
      await expectLater(
        CprintScanDownloader.download(item('')),
        _throwsFailure('这份扫描件缺少文件编号，无法下载'),
      );
    });

    test('扫描件已过期时拒绝下载', () async {
      final expired = item('expired', status: CprintScanItem.expiredBit);
      await expectLater(
        CprintScanDownloader.download(expired),
        _throwsFailure('该文件已过期，不可下载'),
      );
    });
  });
}
