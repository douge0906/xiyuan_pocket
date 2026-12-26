import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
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

  bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    if (_supported) unawaited(_init());
  }

  Future<void> _init() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final web = WebViewController();
      await web.setJavaScriptMode(JavaScriptMode.unrestricted);
      await web.setBackgroundColor(Colors.white);
      await web.setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) {
          if (!mounted || generation != _generation) return;
          setState(() {
            _loading = true;
            _failed = false;
          });
        },
        onPageFinished: (_) {
          if (!mounted || generation != _generation) return;
          setState(() => _loading = false);
        },
        onWebResourceError: (error) {
          if (!mounted ||
              generation != _generation ||
              error.isForMainFrame != true) {
            return;
          }
          setState(() {
            _loading = false;
            _failed = true;
          });
        },
      ));
      if (!mounted || generation != _generation) return;
      setState(() => _web = web);
      await web.loadRequest(Uri.parse(PrincipalMailboxPage.url));
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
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
        title: Text(S.tr('校长信箱')),
        actions: [
          IconButton(
            tooltip: S.tr('刷新'),
            onPressed: _loading
                ? null
                : () {
                    if (web != null && !_failed) {
                      web.reload();
                    } else {
                      unawaited(_init());
                    }
                  },
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: !_supported
          ? Center(child: Text(S.tr('请在手机 App 中打开校长信箱')))
          : SafeArea(
              child: Column(
                children: [
                  if (_loading)
                    const LinearProgressIndicator(minHeight: 2),
                  Expanded(
                    child: Stack(
                      children: [
                        if (web != null)
                          Positioned.fill(child: WebViewWidget(controller: web)),
                        if (_failed)
                          Positioned.fill(
                            child: ColoredBox(
                              color: context.scaffoldColor,
                              child: EmptyState(
                                message: S.tr('信箱页面加载失败'),
                                hint: S.tr('检查网络后重试'),
                                artVariant: EmptyArtVariant.offline,
                                action: FilledButton(
                                  onPressed: () => unawaited(_init()),
                                  child: Text(S.tr('重新加载')),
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
