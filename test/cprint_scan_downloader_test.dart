import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/services/campus/campus_session.dart';
import 'package:xiyuan_pocket/services/campus/cprint_models.dart';
import 'package:xiyuan_pocket/services/campus/cprint_scan_downloader.dart';

CampusBytesResponse _response(
  String contentType,
  List<int> bytes, {
  int statusCode = 200,
}) =>
    CampusBytesResponse(
      statusCode: statusCode,
      bytes: bytes,
      url: 'https://example.invalid/scan',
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
