import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../cancel_token.dart';
import 'campus_session.dart';
import 'cprint_client.dart';
import 'jwgl_client.dart' show CampusException;
import 'cprint_models.dart';
import 'cprint_scan_storage.dart';

/// 下载失败的原因，界面按 [message] 直接显示。
class CprintDownloadFailure implements Exception {
  const CprintDownloadFailure(this.message, {this.needReauth = false});

  final String message;
  final bool needReauth;

  @override
  String toString() => message;
}

/// 下载云打印扫描件到本机。
///
/// 与资源中心的下载不同，这里没有 CDN、没有配额，就是**一个 GET 直接吐字节**。
/// 但有两个坑必须处理：
///  1. `Scan/Download` 可能用 HTTP 200 返回 `Error,下载失败，请重试`、
///     JSON 错误或网关页面。保存前须检查最终地址、响应类型和错误内容。
///  2. PDF / JPEG 不能走 `CampusResponse.body`（那是
///     `utf8.decode(allowMalformed: true)`，坏字节会被替换成 U+FFFD），
///     必须用 `getBytes`。
class CprintScanDownloader {
  CprintScanDownloader._();

  static const int _errorHeadLimit = 4096;

  /// 下载并保存。返回保存后的本地路径。
  ///
  /// 失败抛 [CprintDownloadFailure]；用户取消也抛这个，[message] 为「已取消下载」。
  static Future<String> download(
    CprintScanItem item, {
    CancelToken? cancelToken,
    void Function(int received, int total)? onProgress,
  }) async {
    if (item.jobId.isEmpty) {
      throw const CprintDownloadFailure('这份扫描件缺少文件编号，无法下载');
    }
    if (item.isExpired) {
      throw const CprintDownloadFailure('该文件已过期，不可下载');
    }
    final session = CprintClient.session;
    if (session == null) {
      throw const CprintDownloadFailure('登录状态已失效，请重新授权', needReauth: true);
    }

    // 已经有就不重复下载 —— 服务端文件不会变，重下一遍只是浪费流量。
    final existing = (await CprintScanStorage.byJobId())[item.jobId];
    if (existing != null) {
      final f = File(existing.path);
      if (await f.exists() && await f.length() > 0) {
        onProgress?.call(existing.size, existing.size);
        return existing.path;
      }
      await CprintScanStorage.remove(item.jobId);
    }

    onProgress?.call(0, item.fileSize);
    final CampusBytesResponse res;
    try {
      res = await session.getBytes(
        '${CprintClient.host}/api/client/Scan/Download'
        '?dwJobId=${Uri.encodeQueryComponent(item.jobId)}',
      );
    } on CampusException catch (e) {
      throw CprintDownloadFailure(e.message, needReauth: e.needRelogin);
    } catch (e) {
      throw CprintDownloadFailure('下载失败：$e');
    }
    if (cancelToken?.isCancelled == true) {
      throw const CprintDownloadFailure('已取消下载');
    }
    validateResponse(res);

    final path =
        await CprintScanStorage.targetPath(item.jobId, item.safeFileName);
    final file = File(path);
    final temp = File('$path.part');
    try {
      await temp.parent.create(recursive: true);
      final sink = temp.openWrite();
      try {
        sink.add(res.bytes);
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (cancelToken?.isCancelled == true) {
        if (await temp.exists()) await temp.delete();
        throw const CprintDownloadFailure('已取消下载');
      }
      if (await file.exists()) await file.delete();
      await temp.rename(path);
    } catch (e) {
      if (await temp.exists()) {
        try {
          await temp.delete();
        } catch (_) {}
      }
      if (e is CprintDownloadFailure) rethrow;
      throw CprintDownloadFailure('保存文件失败：$e');
    }

    await CprintScanStorage.record(
      jobId: item.jobId,
      displayName: item.displayName,
      path: path,
    );
    onProgress?.call(res.bytes.length, res.bytes.length);
    return path;
  }

  @visibleForTesting
  static void validateResponse(CampusBytesResponse res) {
    if (res.url.toLowerCase().contains('login')) {
      throw const CprintDownloadFailure('登录状态已失效，请重新授权', needReauth: true);
    }

    // 站点也会用 HTTP 200 返回错误，只检查文本和 JSON，保留文件的原始字节。
    final ct = (res.contentType ?? '').toLowerCase();
    if (ct.contains('text/plain') || ct.contains('application/json')) {
      final headBytes = res.bytes.take(_errorHeadLimit).toList();
      final body = utf8.decode(headBytes, allowMalformed: true).trim();
      if (body.startsWith('Error') || body.startsWith('{')) {
        var (msg, needReauth) = _parseError(body);
        // 纯 ASCII 的 JSON 即使声明 GBK，也能正确还原 Unicode 转义。
        // 其他字段截断产生的替换字符不影响已提取的消息。
        final nonUtf8Charset = _hasNonUtf8Charset(ct);
        if (msg.contains('\uFFFD') ||
            (nonUtf8Charset &&
                headBytes.any((b) => b > 0x7F) &&
                msg.codeUnits.any((u) => u > 0x7F))) {
          msg = '';
        }
        throw CprintDownloadFailure(
          msg.isEmpty ? '下载失败，请稍后重试' : msg,
          needReauth: needReauth,
        );
      }
    }
    if (!res.ok) {
      throw CprintDownloadFailure('下载失败（HTTP ${res.statusCode}）');
    }
    if (ct.contains('text/html')) {
      throw const CprintDownloadFailure('下载失败，请稍后重试');
    }
    if (res.bytes.isEmpty) {
      throw const CprintDownloadFailure('下载到的文件是空的，请稍后重试');
    }
  }

  static bool _hasNonUtf8Charset(String contentType) {
    const compatible = {'', 'utf-8', 'utf8', 'us-ascii', 'ascii'};
    try {
      final charset = ContentType.parse(contentType).charset?.trim() ?? '';
      return !compatible.contains(charset);
    } on HttpException {
      // 参数格式不合法时按未声明字符集处理，保留站点错误和授权码。
      return false;
    }
  }

  static (String, bool) _parseError(String body) {
    if (body.startsWith('Error,') || body.startsWith('Error，')) {
      return (body.substring(6).trim(), false);
    }
    if (!body.startsWith('{')) return ('', false);

    final decoded = _tryDecodeJson(body);
    final Object? rawMsg;
    final bool needReauth;
    if (decoded is Map) {
      final code = int.tryParse('${decoded['code'] ?? ''}'.trim());
      needReauth = code == CprintError.notLoggedIn;
      rawMsg = decoded['message'] ?? decoded['Message'] ?? decoded['msg'];
    } else {
      // JSON 可能被截断。只取完整的字符串交给 JSON 解码器还原转义。
      final quoted =
          RegExp(r'"(?:message|Message|msg)"\s*:\s*("(?:[^"\\]|\\.)*")')
              .firstMatch(body)
              ?.group(1);
      rawMsg = quoted == null ? null : _tryDecodeJson(quoted);
      needReauth = RegExp(r'"code"\s*:\s*"?4"?(?=\s*[,}])').hasMatch(body);
    }
    return (rawMsg is String ? rawMsg.trim() : '', needReauth);
  }

  static Object? _tryDecodeJson(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  /// 删除本机文件（只删本机，不动服务器上的扫描件）。
  static Future<void> deleteLocal(String jobId) =>
      CprintScanStorage.remove(jobId);
}
