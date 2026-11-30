import 'dart:io';

import 'package:flutter/foundation.dart';

/// 统一认证连通性诊断（2026-10-20）。
///
/// 用来回答一个具体问题：「App 说连不上，但浏览器能登录」到底卡在哪一步。
/// 分别探测登录页与验证码接口 —— 这两个地址的可用性经常不一致
/// （学校 WAF 可能只挡接口，不挡 HTML 页面）。
class CasDiagnostics {
  CasDiagnostics._();

  static const String casBase = 'https://wxcas.cwxu.edu.cn';
  static const String loginPage = '$casBase/lyuapServer/login';
  static const String kaptcha = '$casBase/lyuapServer/kaptcha';

  static Future<List<CasProbe>> run() async {
    final results = <CasProbe>[];
    for (final item in <({String label, String url})>[
      (label: '登录页面', url: loginPage),
      (label: '验证码图片', url: kaptcha),
    ]) {
      results.add(await _probe(item.label, item.url));
    }
    return results;
  }

  static Future<CasProbe> _probe(String label, String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..userAgent = 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36';
    final started = DateTime.now();
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.acceptHeader, 'text/html,application/json,*/*');
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await res.transform(const SystemEncoding().decoder).join();
      final ms = DateTime.now().difference(started).inMilliseconds;
      final looksHtml = body.trimLeft().startsWith('<');
      debugPrint('[diag] $label → HTTP ${res.statusCode} ${ms}ms '
          '${looksHtml ? 'html' : 'data'} ${body.length}B');
      if (res.statusCode == 200) {
        return CasProbe(label: label, ok: true, detail: '通了 · 用时 $ms 毫秒');
      }
      return CasProbe(
        label: label,
        ok: false,
        detail: res.statusCode == 403 || res.statusCode == 401
            ? '被学校挡住了，过一会儿再试'
            : '能连上，但学校那边没给内容',
      );
    } on SocketException {
      return CasProbe(label: label, ok: false, detail: '连不上，看看是不是断网了');
    } on HandshakeException {
      return CasProbe(
          label: label, ok: false, detail: '连接没建起来，换个网络再试');
    } catch (e) {
      debugPrint('[diag] $label 异常：$e');
      return CasProbe(label: label, ok: false, detail: '出错了，稍后再试');
    } finally {
      client.close(force: true);
    }
  }
}

class CasProbe {
  const CasProbe({required this.label, required this.ok, required this.detail});

  final String label;
  final bool ok;
  final String detail;
}
