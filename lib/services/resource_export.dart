import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

abstract final class ResourceExport {
  static const _channel = MethodChannel('wxxy/resource_exports');
  static final _active = <String>{};
  static bool get available =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> showDownloads(BuildContext context) async {
    try {
      if (await _channel.invokeMethod<bool>('openDownloads') == true) return;
    } catch (_) {}
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('打开手机的文件管理，进入「下载」查看掌上锡院文件夹。')));
    }
  }

  static Future<void> save(BuildContext context, String path,
      {bool choose = false}) async {
    if (!available) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已保存至资源中心的「我的下载」')));
      return;
    }
    if (!_active.add(path)) return;
    String? label;
    var failed = false;
    try {
      label = await _channel
          .invokeMethod<String>('export', {'path': path, 'choose': choose});
    } catch (_) {
      failed = true;
    } finally {
      _active.remove(path);
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          duration: const Duration(seconds: 6),
          content: Text(failed
              ? '手机目录写入失败，文件仍在「资源中心 → 我的下载」'
              : label ?? '已取消另存，文件仍在「我的下载」'),
          action: failed
              ? SnackBarAction(
                  label: '另存为',
                  onPressed: () {
                    if (context.mounted) save(context, path, choose: true);
                  })
              : label != null && !choose && label.startsWith('已保存到')
                  ? SnackBarAction(
                      label: '查看下载',
                      onPressed: () {
                        if (context.mounted) showDownloads(context);
                      })
                  : null));
  }
}
