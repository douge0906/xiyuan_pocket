import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/control_config.dart';
import '../theme/app_theme.dart';
import 'control_service.dart';
import 'update_installer.dart';
import 'app_locale.dart';

/// 控制台版本更新提示。
///
/// 只做三件事：
/// 1. 公共接口查最新版本，不要求登录；
/// 2. 与本地版本比较，新版本才提示；
/// 3. 下载地址必须在白名单域名内，用系统浏览器打开。
class AppUpdateService {
  AppUpdateService._();

  static const String _kPromptedVersion = 'app_update_prompted_version_v1';

  static Future<void> checkAndPrompt(BuildContext context) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final release = await ControlService.fetchAppRelease();
    if (release == null) return;

    final latest = (release['latestVersion'] ?? '').toString().trim();
    if (latest.isEmpty) return;

    final info = await PackageInfo.fromPlatform();
    if (_compare(latest, info.version) <= 0) return;

    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_kPromptedVersion) == latest) return;

    final url = (release['downloadUrl'] ?? '').toString().trim();
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return;
    if (uri.scheme != 'https' && uri.scheme != 'http') return;
    if (!ControlConfig.updateDownloadHosts.contains(uri.host)) return;
    if (!context.mounted) return;

    final notes = (release['notes'] ?? '').toString().trim();
    // 🔴 「本版本已提示过」必须在弹窗**真正展示之后**才落盘。
    //    写在 showDialog 之前时，只要弹窗前进程被杀或 context 已卸载，
    //    这一版就永远不会再提示（用户彻底收不到更新）。
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.trArgs('发现新版本 v{v}', {'v': latest})),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              notes.isEmpty ? '新版本已准备好，建议连接 WiFi 后更新。' : notes,
              style: const TextStyle(fontSize: AppTheme.fontSmall, height: 1.6),
            ),
            const SizedBox(height: 10),
            Text(
              '当前版本 ${info.version}',
              style: TextStyle(fontSize: AppTheme.fontSmall, color: context.textTertiary),
            ),
          ],
        ),
        // 三个出口，语义分开：
        //   更新     —— 立即走应用内下载；
        //   稍后     —— 只关掉这一次，下次启动还问；
        //   跳过此版本 —— 明确不想装这一版，才记下来不再提示。
        // 以前「稍后」和「跳过」是同一个按钮，用户想晚点更新，点完却
        // 再也收不到这个版本的提示。
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(S.tr('稍后')),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              unawaited(prefs.setString(_kPromptedVersion, latest));
            },
            child: Text(S.tr('跳过此版本')),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              unawaited(_installInApp(context, uri, latest));
            },
            child: Text(S.tr('更新')),
          ),
        ],
      ),
    );
  }

  /// 「检查更新」—— 用户**手动**点版本号时调用（2026-11-03）。
  ///
  /// 与 [checkAndPrompt] 的区别：
  ///   - [checkAndPrompt] 是启动时自动跑，受「每版本只提示一次」约束
  ///     （`_kPromptedVersion`），提示过一次这个版本就不再弹；
  ///   - 本方法是**用户主动点**，必须**无视那个约束** —— 否则用户点完没反应
  ///     会以为功能坏了，这正是「版本号是死点击区」修完最容易犯的新错。
  ///
  /// 三种结果都必须给反馈：有新版本（弹窗）/ 已是最新（提示）/ 查不到
  /// （提示网络问题），不能静默返回。
  static Future<void> checkManually(BuildContext context) async {
    if (kIsWeb) {
      // Web 端没有应用商店式更新：版本随网页资源一起发布，
      // 「更新」等价于「重新加载页面」。这里直接给反馈，不静默返回。
      await reloadWebPage(context);
      return;
    }
    if (!Platform.isAndroid) {
      _toast(context, '当前平台不支持检查更新');
      return;
    }
    final release = await ControlService.fetchAppRelease();
    if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    if (release == null) {
      _toast(context, '无法获取版本信息，请检查网络后重试');
      return;
    }

    final latest = (release['latestVersion'] ?? '').toString().trim();
    final info = await PackageInfo.fromPlatform();
    if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    if (latest.isEmpty) {
      _toast(context, '无法获取版本信息，请稍后重试');
      return;
    }
    if (_compare(latest, info.version) <= 0) {
      _toast(context, '已是最新版本 v${info.version}');
      return;
    }

    final url = (release['downloadUrl'] ?? '').toString().trim();
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) {
      _toast(context, '新版本 v$latest 已发布，但下载地址无效');
      return;
    }
    if (uri.scheme != 'https' && uri.scheme != 'http') {
      _toast(context, '新版本 v$latest 已发布，但下载地址不安全');
      return;
    }
    if (!ControlConfig.updateDownloadHosts.contains(uri.host)) {
      _toast(context, '新版本 v$latest 已发布，但下载地址不在白名单内');
      return;
    }

    final notes = (release['notes'] ?? '').toString().trim();
    final skipped = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(S.trArgs('发现新版本 v{v}', {'v': latest})),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              notes.isEmpty ? '新版本已准备好，建议连接 WiFi 后更新。' : notes,
              style: const TextStyle(fontSize: AppTheme.fontSmall, height: 1.6),
            ),
            const SizedBox(height: 10),
            Text(
              '当前版本 ${info.version}',
              style: TextStyle(fontSize: AppTheme.fontSmall, color: context.textTertiary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(S.tr('稍后，不再提醒')),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              unawaited(_installInApp(context, uri, latest));
            },
            child: Text(S.tr('更新')),
          ),
        ],
      ),
    );
    if (skipped == true) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kPromptedVersion, latest);
    }
  }

  /// 应用内下载并拉起安装器。
  ///
  /// 2026-12-01：用户问「app 内直接更新的功能没了」—— 1.0.x 重写时确实丢了，
  /// 2.6.x 是有的（Dio 下载 + open_filex + REQUEST_INSTALL_PACKAGES）。这里补回来，
  /// 并且把「下载失败」与「系统不给装」分开说，否则用户只会看到一句『下载失败』。
  static Future<void> _installInApp(
      BuildContext context, Uri uri, String latest) async {
    if (!context.mounted) return;
    final progress = ValueNotifier<double>(0);
    var cancelled = false;
    var dialogOpen = true;
    final navigator = Navigator.of(context, rootNavigator: true);

    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _InstallProgressDialog(
        version: latest,
        progress: progress,
        onCancel: () {
          cancelled = true;
          dialogOpen = false;
          Navigator.of(ctx).pop();
        },
      ),
    ));

    final result = await UpdateInstaller.downloadAndInstall(
      uri: uri,
      progress: progress,
      isCancelled: () => cancelled,
    );
    if (dialogOpen && navigator.canPop()) navigator.pop();
    if (!context.mounted) return;

    switch (result) {
      case UpdateInstallResult.launched:
        _toast(context, '下载好了，按系统提示点「安装」就行');
      case UpdateInstallResult.cancelled:
        break;
      case UpdateInstallResult.downloadFailed:
        await _showDownloadFailed(context, uri, latest);
      case UpdateInstallResult.installBlocked:
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              side: BorderSide(color: ctx.borderColor),
            ),
            title: Row(children: [
              Expanded(child: Text(S.tr('系统拦下了安装'))),
              IconButton(
                tooltip: S.tr('关闭'),
                icon: Icon(Icons.close_rounded, size: 20, color: ctx.textTertiary),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ]),
            content: Text(
              '安装包已经下好了，但系统不允许掌上锡院安装应用。\n\n'
              '去「设置 → 应用 → 掌上锡院 → 安装未知应用」打开开关，'
              '再回来点一次更新即可。',
              style: const TextStyle(fontSize: AppTheme.fontSmall, height: 1.6),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(S.tr('知道了')),
              ),
            ],
          ),
        );
    }
  }

  /// 下载失败给两条真路：重试一次，或者退回浏览器下载。
  /// 只弹一句 toast 等于把用户扔在原地 —— 他不知道该干什么。
  static Future<void> _showDownloadFailed(
      BuildContext context, Uri uri, String latest) async {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          side: BorderSide(color: ctx.borderColor),
        ),
        title: Row(children: [
          Expanded(child: Text(S.tr('下载没成功'))),
          IconButton(
            tooltip: S.tr('关闭'),
            icon: Icon(Icons.close_rounded, size: 20, color: ctx.textTertiary),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ]),
        content: Text(
          '可能是网络断了，或者下到一半被系统清掉了。\n\n'
          '可以再试一次；一直不行就用浏览器下载，效果一样。',
          style: const TextStyle(fontSize: AppTheme.fontSmall, height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            },
            child: Text(S.tr('用浏览器下载')),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              unawaited(_installInApp(context, uri, latest));
            },
            child: Text(S.tr('再试一次')),
          ),
        ],
      ),
    );
  }

  static void _toast(BuildContext context, String msg) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Web 端「重新加载页面」。
  ///
  /// Web 版没有应用商店式更新：新版本随网页资源一起发布，
  /// 所以「检查更新」在 Web 上就等于重新拉一次页面。
  ///
  /// 这里用已有的 `url_launcher` 把当前地址在**当前标签页**打开
  /// （`webOnlyWindowName: '_top'`），不引新依赖；也不用 `dart:js_util`
  /// ——那个只能在 Web 编译，本文件要同时编进安卓包。
  static Future<void> reloadWebPage(BuildContext context) async {
    if (!kIsWeb) return;
    // 先把 messenger 抓出来：await 之后不能再用 BuildContext（lint 会报
    // use_build_context_synchronously）。
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('正在重新加载页面…')));
    var ok = false;
    try {
      ok = await launchUrl(
        Uri.parse(Uri.base.toString()),
        webOnlyWindowName: '_top',
      );
    } catch (_) {
      ok = false;
    }
    if (!ok) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('页面刷新失败，请手动刷新浏览器')));
    }
  }

  static int _compare(String a, String b) {
    int seg(String s) {
      // 容忍 `v1.0.9` / `V1.0.9` 这类带前缀的写法：原来的正则直接把整段
      // 判成 0，`_compare('v1.0.9','1.0.8')` 会得 -1（把新版本当旧版本，
      // 静默不提示）。控制台现在返回不带前缀的「1.0.8」，一旦改成
      // 「v1.0.9」就会永久失效。
      final cleaned = s.trim().replaceFirst(RegExp(r'^[vV]'), '');
      final m = RegExp(r'^\d+').firstMatch(cleaned);
      return m == null ? 0 : int.parse(m.group(0)!);
    }

    final pa = a.split('.').map(seg).toList();
    final pb = b.split('.').map(seg).toList();
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < len; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va - vb;
    }
    // 数字段完全相等时，带 `-beta` / `-rc1` 这类后缀的是预发布版，比正式版旧。
    // 不做这一步的话 `_compare('1.0.9-beta','1.0.9')` 得 0，预发布包与正式包
    // 被判成同一版本，既有用户收不到正式版提示。
    final preA = a.contains('-');
    final preB = b.contains('-');
    if (preA != preB) return preA ? -1 : 1;
    return 0;
  }
}

/// 下载进度框：居中小盒子 + 右上角 ×（点 × 等于取消），并拦返回键 ——
/// 下载中误触返回会让用户以为「点了一下就没了」。
class _InstallProgressDialog extends StatelessWidget {
  const _InstallProgressDialog({
    required this.version,
    required this.progress,
    required this.onCancel,
  });

  final String version;
  final ValueNotifier<double> progress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          side: BorderSide(color: context.borderColor),
        ),
        title: Row(children: [
          Expanded(child: Text(S.trArgs('正在下载 v{v}', {'v': version}))),
          IconButton(
            tooltip: S.tr('取消'),
            icon: Icon(Icons.close_rounded, size: 20, color: context.textTertiary),
            onPressed: onCancel,
          ),
        ]),
        content: ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (ctx, value, _) {
            final pct = (value * 100).clamp(0, 100).toStringAsFixed(0);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: value <= 0 ? null : value,
                    minHeight: 6,
                    backgroundColor: ctx.borderColor,
                    valueColor:
                        AlwaysStoppedAnimation(AppTheme.primaryColor),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  value <= 0 ? '正在连接…' : '已下载 $pct%',
                  style: TextStyle(
                      fontSize: AppTheme.fontSmall, color: ctx.textTertiary),
                ),
                const SizedBox(height: 6),
                Text(
                  '下完会自动打开安装界面，中途可以取消。',
                  style: TextStyle(
                      fontSize: AppTheme.fontSmall, color: ctx.textTertiary),
                ),
              ],
            );
          },
        ),
        actions: [
          TextButton(onPressed: onCancel, child: Text(S.tr('取消'))),
        ],
      ),
    );
  }
}
