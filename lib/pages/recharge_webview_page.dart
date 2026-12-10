import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/dorm_service.dart';
import '../services/net_mode.dart';
import '../theme/app_theme.dart';
import '../services/app_locale.dart';

/// 充值页（官方 H5，**App 内置**）。
///
/// 为什么不用系统浏览器：校外跳的是 WebVPN 网关地址，浏览器里没有 App 的登录态，
/// 会先要求手动登录一次；两块式「先开登录页再开充值页」在 Android 上还会互相顶掉
/// （2026-10-26 实测「无法进入页面」）。
///
/// 做法：把 App 已持有的**网关 cookie 注入 WebView**，然后直接加载充值页 ——
/// 不跳浏览器、不用二次登录、校内校外同一套逻辑。
class RechargeWebViewPage extends StatefulWidget {
  const RechargeWebViewPage({
    super.key,
    required this.url,
    this.title = '充值',
  }) : isCard = false;

  const RechargeWebViewPage.card({super.key})
      : isCard = true,
        url = '',
        title = '一卡通充值';

  /// 最终要展示的页面。
  final String url;

  final bool isCard;

  final String title;

  @override
  State<RechargeWebViewPage> createState() => _RechargeWebViewPageState();
}

typedef RechargeLinks = ({String warmup, String target});

Future<RechargeLinks?> prepareCardRecharge({
  Future<void> Function() ensureNetwork = NetMode.ensureFresh,
  Future<String?> Function() login = DormService.loginOrError,
  Future<String?> Function() prepare = DormService.cardBagLoginUrl,
  String? Function() destination = DormService.cardBagRechargeUrl,
  CampusNetMode Function()? network,
}) async {
  CampusNetMode mode() => network?.call() ?? NetMode.current;
  for (var attempt = 0; attempt < 2; attempt++) {
    await ensureNetwork();
    final before = mode();
    if (before == CampusNetMode.offline) return null;
    final error = await login();
    if (mode() != before) continue;
    if (error != null) return null;
    final warmup = await prepare();
    await ensureNetwork();
    if (mode() != before) continue;
    final target = destination();
    if (warmup == null || warmup.isEmpty || target == null) return null;
    return (warmup: warmup, target: target);
  }
  return null;
}

enum RechargeStep { wait, openTarget, ready }

RechargeStep rechargeStep(
    String finished, String current, String warmup, String target) {
  final page = Uri.tryParse(finished);
  if (page == null || !page.hasAuthority || page != Uri.tryParse(current)) {
    return RechargeStep.wait;
  }
  bool matches(String expected) {
    final url = Uri.parse(expected);
    return page.scheme == url.scheme &&
        page.host == url.host &&
        page.port == url.port &&
        page.path.replaceFirst(RegExp(r'/+$'), '') ==
            url.path.replaceFirst(RegExp(r'/+$'), '');
  }

  if (matches(target)) return RechargeStep.ready;
  if (matches(warmup)) return RechargeStep.openTarget;
  return RechargeStep.wait;
}

class _RechargeWebViewPageState extends State<RechargeWebViewPage> {
  late final WebViewController _ctl;
  bool _loading = true;

  /// 首次加载：显示居中的简约 loading（后续跳转只用顶部细条，不打断视线）。
  bool _firstLoad = true;
  String? _error;
  int _navigation = 0;
  bool _preparing = false;
  String? _warmup;

  @override
  void initState() {
    super.initState();
    _ctl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            _navigation++;
            if (mounted && !_loading) setState(() => _loading = true);
          },
          onPageFinished: (finished) async {
            final warmup = _warmup;
            final pending = _pendingUrl;
            if (warmup != null && pending != null) {
              final navigation = _navigation;
              try {
                final current = await _ctl.currentUrl();
                if (!mounted ||
                    navigation != _navigation ||
                    _pendingUrl == null ||
                    _error != null) {
                  return;
                }
                final step =
                    rechargeStep(finished, current ?? '', warmup, pending);
                if (step != RechargeStep.wait) {
                  _pendingUrl = null;
                  if (step == RechargeStep.openTarget) {
                    await _ctl.loadRequest(Uri.parse(pending));
                    return;
                  }
                }
              } catch (_) {
                if (mounted) setState(() => _error = S.tr('充值页准备失败，请稍后重试'));
              }
            }
            if (mounted) {
              setState(() {
                _loading = false;
                _firstLoad = false;
              });
            }
          },
          onWebResourceError: (e) {
            // 只有主框架加载失败才算错误（子资源失败很常见，不打扰用户）
            if (e.isForMainFrame == true && mounted) {
              setState(() {
                _loading = false;
                _error = e.description;
              });
            }
          },
        ),
      );
    _prepare();
  }

  Future<void> _prepare() async {
    if (_preparing || !mounted) return;
    _preparing = true;
    _navigation++;
    _pendingUrl = null;
    setState(() {
      _firstLoad = true;
      _error = null;
      _loading = true;
    });
    try {
      final links = widget.isCard ? await prepareCardRecharge() : null;
      if (!mounted) return;
      if (widget.isCard && links == null) {
        setState(() {
          _loading = false;
          _firstLoad = false;
          _error = NetMode.current == CampusNetMode.offline
              ? S.tr('网络不可用，请连接校园网或检查网络后重试')
              : S.tr('充值页准备失败，请稍后重试');
        });
        return;
      }
      final warm = links?.warmup;
      final target = links?.target ?? widget.url;
      _warmup = warm;
      // 校外：把网关登录态注入 WebView，页面直接就是已登录状态
      if (NetMode.current == CampusNetMode.webvpn) {
        final cookies = DormService.vpnCookies;
        if (cookies.isNotEmpty) {
          final cm = WebViewCookieManager();
          for (final e in cookies.entries) {
            try {
              await cm.setCookie(WebViewCookie(
                name: e.key,
                value: e.value,
                domain: 'webvpn.cwxu.edu.cn',
                path: '/',
              ));
            } catch (_) {
              // 单个 cookie 失败不致命：页面会退化成要求登录
            }
          }
        }
      }
      if (!mounted) return;
      if (warm != null && warm.isNotEmpty) {
        _pendingUrl = target;
        await _ctl.loadRequest(Uri.parse(warm));
      } else {
        await _ctl.loadRequest(Uri.parse(target));
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _firstLoad = false;
          _loading = false;
          _error = S.tr('充值页准备失败，请稍后重试');
        });
      }
    } finally {
      _preparing = false;
    }
  }

  /// warmup 完成后要跳的主地址（null = 直接加载的就是主地址）。
  String? _pendingUrl;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.scaffoldColor,
      // 顶栏做窄：WebView 页面要尽量把高度留给内容
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(46),
        child: AppBar(
          toolbarHeight: 46,
          elevation: 0,
          scrolledUnderElevation: 0,
          backgroundColor: context.scaffoldColor,
          surfaceTintColor: Colors.transparent,
          centerTitle: true,
          shape: Border(bottom: BorderSide(color: context.borderColor)),
          titleSpacing: 0,
          title: Text(widget.title,
              style: TextStyle(
                  fontSize: AppTheme.fontTitle,
                  fontWeight: FontWeight.w600,
                  color: context.textPrimary)),
          actions: [
            IconButton(
              tooltip: S.tr('重新加载'),
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.refresh_rounded,
                  size: 20, color: context.textSecondary),
              onPressed: () => widget.isCard || _pendingUrl != null || _error != null
                  ? _prepare()
                  : _ctl.reload(),
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _ctl),
          // 首次加载：居中简约 loading
          if (_loading && _firstLoad)
            Positioned.fill(
              child: ColoredBox(
                color: context.scaffoldColor,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 26,
                        height: 26,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: context.textTertiary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(S.tr('正在打开充值页…'),
                          style: TextStyle(
                              fontSize: AppTheme.fontSmall,
                              color: context.textTertiary)),
                    ],
                  ),
                ),
              ),
            ),
          // 后续跳转：只在顶部走一条细线，不遮挡内容
          if (_loading && !_firstLoad)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (_error != null)
            Positioned.fill(
              child: ColoredBox(
                color: context.scaffoldColor,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(S.tr('页面加载失败'),
                            style: TextStyle(
                                fontSize: AppTheme.fontTitle,
                                fontWeight: FontWeight.w600,
                                color: context.textPrimary)),
                        const SizedBox(height: 8),
                        Text(_error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: AppTheme.fontSmall,
                                color: context.textTertiary)),
                        const SizedBox(height: 16),
                        OutlinedButton(
                          onPressed: () => _prepare(),
                          child: Text(S.tr('重试')),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
