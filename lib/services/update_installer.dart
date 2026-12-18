import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

/// 应用内更新：把 APK 下到缓存目录，再交给系统安装器。
///
/// 为什么要有这个：1.0.x 重写时只保留了「去下载 → 打开浏览器」，
/// 用户得自己去通知栏找文件、点安装，等于把更新的最后两步丢给了用户。
/// 2.6.x 那版是有这个的（`lib/services/app_updater.dart`：Dio 下载 +
/// open_filex 拉起安装器 + `REQUEST_INSTALL_PACKAGES`），本轮把它补回来。
///
/// 只做「下载 + 拉起安装界面」：装不装、要不要授权「安装未知应用」
/// 由系统决定，App 不碰这些。
enum UpdateInstallResult {
  /// 已经拉起系统安装界面（用户在系统界面里点安装或取消，不归我们管）。
  launched,

  /// 用户中途点了取消。
  cancelled,

  /// 下载失败：网络异常、状态码不对、文件不像 APK。
  downloadFailed,

  /// 系统不给装：没授权「安装未知应用」或没有能处理 APK 的应用。
  installBlocked,
}

class UpdateInstaller {
  UpdateInstaller._();

  /// 小于这个字节数基本可以断定不是完整安装包（1.1.0 的包 22MB 出头）。
  static const int _minApkBytes = 512 * 1024;

  /// 下载并拉起安装器。
  ///
  /// [progress] 0..1，拿不到总长度时保持 0（进度条会走不确定态）。
  /// [isCancelled] 每写一块回调一次，返回 true 就停手并删掉半截文件。
  static Future<UpdateInstallResult> downloadAndInstall({
    required Uri uri,
    required ValueNotifier<double> progress,
    required bool Function() isCancelled,
    Listenable? cancellation,
    Duration idleTimeout = const Duration(seconds: 30),
  }) async {
    if (isCancelled()) return UpdateInstallResult.cancelled;
    File? apk;
    var launched = false;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    void interrupt() {
      if (isCancelled()) client.close(force: true);
    }

    cancellation?.addListener(interrupt);
    try {
      final dir = await getTemporaryDirectory();
      if (isCancelled()) return UpdateInstallResult.cancelled;
      apk = File(
          '${dir.path}/xiyuan_update_${DateTime.now().millisecondsSinceEpoch}.apk');

      final req = await client.getUrl(uri).timeout(idleTimeout);
      req.headers.set(HttpHeaders.userAgentHeader, 'xiyuan-pocket');
      final res = await req.close().timeout(idleTimeout);
      if (isCancelled()) return UpdateInstallResult.cancelled;
      if (res.statusCode != HttpStatus.ok) {
        debugPrint('[update] 下载失败：HTTP ${res.statusCode}');
        return UpdateInstallResult.downloadFailed;
      }

      final total = res.contentLength;
      final sink = apk.openWrite();
      var received = 0;
      try {
        await for (final chunk in res.timeout(idleTimeout)) {
          if (isCancelled()) break;
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            progress.value = (received / total).clamp(0.0, 1.0);
          }
        }
      } finally {
        await sink.close();
      }

      if (isCancelled()) return UpdateInstallResult.cancelled;
      if ((total >= 0 && received != total) ||
          received < _minApkBytes ||
          !await _looksLikeApk(apk)) {
        return UpdateInstallResult.downloadFailed;
      }
      progress.value = 1;
      if (isCancelled()) return UpdateInstallResult.cancelled;
      final opened = await OpenFilex.open(
        apk.path,
        type: 'application/vnd.android.package-archive',
      );
      debugPrint('[update] 安装器返回：${opened.type} ${opened.message}');
      switch (opened.type) {
        case ResultType.done:
          launched = true;
          return UpdateInstallResult.launched;
        case ResultType.noAppToOpen:
        case ResultType.permissionDenied:
          return UpdateInstallResult.installBlocked;
        default:
          return UpdateInstallResult.downloadFailed;
      }
    } catch (e) {
      if (isCancelled()) return UpdateInstallResult.cancelled;
      debugPrint('[update] 下载异常：$e');
      return UpdateInstallResult.downloadFailed;
    } finally {
      cancellation?.removeListener(interrupt);
      client.close(force: true);
      if (!launched && apk != null) await _tryDelete(apk);
    }
  }

  /// APK 本质是 zip：前两个字节必须是 `PK`。
  ///
  /// 比只校验长度可靠得多 —— 被网关拦截时常见的是「200 + 一段 HTML」，
  /// 那种文件也有几百 KB。
  static Future<bool> _looksLikeApk(File f) async {
    try {
      final head = await f.openRead(0, 4).first;
      return head.length >= 2 && head[0] == 0x50 && head[1] == 0x4B;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _tryDelete(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } catch (_) {
      // 删不掉就留给系统清理临时目录，不值得打扰用户。
    }
  }
}
