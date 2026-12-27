import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../services/app_locale.dart';
import '../../theme/app_theme.dart';
import '../../widgets/empty_state_art.dart';
import '../../widgets/state_views.dart';
import '../../widgets/style_chrome.dart';

/// 无锡学院校长信箱：官网的留言表单需要验证码，证书/会话也由官网自己维护，
/// 这里直接用 WebView 承载原站，不解析、不代填、不保存用户填写内容。
class PrincipalMailboxPage extends StatefulWidget {
  const PrincipalMailboxPage({super.key});

  static const String url =
      'https://www.cwxu.edu.cn/ldxx-xz.jsp?urltype=tree.TreeTempUrl&wbtreeid=1324';

  @override
  State<PrincipalMailboxPage> createState() => _PrincipalMailboxPageState();
}

class _PrincipalMailboxPageState extends State<PrincipalMailboxPage> {
  WebViewController? _web;
  bool _loading = true;
  bool _failed = false;
  int _generation = 0;
  Timer? _deadline;
  bool _opened = false;
  bool _openingBrowser = false;

  bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    if (_supported) unawaited(_init());
  }

  @override
  void dispose() {
    _deadline?.cancel();
    super.dispose();
  }

  void _startLoading(int generation) {
    if (!mounted || generation != _generation) return;
    // 同一轮跳转共用一个截止时间，避免重定向反复延长等待。
    _deadline ??= Timer(const Duration(seconds: 20), () {
      _finish(generation, failed: true);
    });
    setState(() {
      _loading = true;
      _failed = false;
    });
  }

  void _finish(int generation, {required bool failed}) {
    if (!mounted || generation != _generation) return;
    _deadline?.cancel();
    _deadline = null;
    setState(() {
      _loading = false;
      _failed = failed;
      if (!failed) _opened = true;
      if (failed && !_opened) {
        _generation++;
        _web = null;
      }
    });
  }

  Future<void> _openInBrowser() async {
    if (_openingBrowser) return;
    _openingBrowser = true;
    try {
      final opened = await launchUrl(Uri.parse(PrincipalMailboxPage.url),
          mode: LaunchMode.externalApplication);
      if (opened) return;
    } catch (_) {
      // 设备上没有可处理此链接的应用。
    } finally {
      _openingBrowser = false;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.tr('没能打开浏览器，请稍后重试'))),
    );
  }

  Future<void> _init() async {
    final generation = ++_generation;
    _deadline?.cancel();
    _deadline = null;
    _web = null;
    _opened = false;
    _startLoading(generation);
    try {
      final web = WebViewController();
      await web.setJavaScriptMode(JavaScriptMode.unrestricted);
      await web.setBackgroundColor(Colors.white);
      await web.setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) => _startLoading(generation),
        onPageFinished: (_) => _finish(generation, failed: false),
        onWebResourceError: (error) {
          if (error.isForMainFrame == true) _finish(generation, failed: true);
        },
      ));
      if (!mounted || generation != _generation) return;
      setState(() => _web = web);
      await web.loadRequest(Uri.parse(PrincipalMailboxPage.url));
    } catch (_) {
      _finish(generation, failed: true);
    }
  }

  Future<void> _goBack() async {
    final web = _web;
    if (web != null) {
      try {
        if (await web.canGoBack()) {
          await web.goBack();
          return;
        }
      } catch (_) {
        // WebView 尚未附着时可能抛异常，直接按无历史处理。
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final web = _web;
    // 系统返回键先在网页历史里退，退到底才关页面。
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_goBack());
      },
      child: StyledPageScaffold(
        appBar: AppBar(
          centerTitle: true,
          scrolledUnderElevation: 0,
          backgroundColor: context.styledBarColor,
          leading: IconButton(
            tooltip: S.tr('返回'),
            onPressed: _goBack,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(S.tr('校长信箱'), overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: S.tr('在浏览器中打开'),
              onPressed: _openInBrowser,
              icon: const Icon(Icons.open_in_new_rounded),
            ),
            if (_supported)
              IconButton(
                tooltip: S.tr('重新打开信箱首页'),
                // 只重新访问入口，不重放可能包含表单内容的请求。
                onPressed: _loading ? null : _init,
                icon: const Icon(Icons.refresh_rounded),
              ),
          ],
        ),
        body: !_supported
            ? Center(
                child: FilledButton.icon(
                onPressed: _openInBrowser,
                icon: const Icon(Icons.open_in_new_rounded),
                label: Text(S.tr('在浏览器中打开')),
              ))
            : SafeArea(
                child: Column(
                  children: [
                    if (_loading) const LinearProgressIndicator(minHeight: 2),
                    if (_failed && _opened)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(S.tr('网页响应异常。若已提交留言，请先核实结果，避免重复提交。'),
                            style: TextStyle(color: context.warningColor)),
                      ),
                    Expanded(
                      child: Stack(
                        children: [
                          if (web != null)
                            Positioned.fill(
                                child: WebViewWidget(controller: web)),
                          if (_failed && !_opened)
                            Positioned.fill(
                              child: ColoredBox(
                                color: context.scaffoldColor,
                                child: EmptyState(
                                  message: S.tr('信箱页面加载失败'),
                                  hint: S.tr('检查网络后重试'),
                                  artVariant: EmptyArtVariant.offline,
                                  action: Wrap(
                                    alignment: WrapAlignment.center,
                                    spacing: 8,
                                    children: [
                                      FilledButton(
                                        onPressed: _init,
                                        child: Text(S.tr('重新加载')),
                                      ),
                                      OutlinedButton(
                                        onPressed: _openInBrowser,
                                        child: Text(S.tr('在浏览器中打开')),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
