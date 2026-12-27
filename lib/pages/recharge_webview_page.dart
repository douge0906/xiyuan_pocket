import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/app_locale.dart';
import '../services/campus/cas_client.dart';
import '../services/campus/webvpn.dart';
import '../services/dorm_service.dart';
import '../services/net_mode.dart';
import '../widgets/deer_art.dart';
import '../theme/app_theme.dart';

/// 每次从业务参数打开官方 H5，重试时重新取票，不重放之前的页面或支付请求。
class RechargeWebViewPage extends StatefulWidget {
  const RechargeWebViewPage.electricity(
      {super.key, required int this.feeitemid})
      : title = '电费充值';

  const RechargeWebViewPage.card({super.key})
      : feeitemid = null,
        title = '一卡通充值';

  final int? feeitemid;
  final String title;

  @override
  State<RechargeWebViewPage> createState() => _RechargeWebViewPageState();
}

typedef RechargeLinks = ({String? warmup, String target});

/// prepare 包含登录和取票。两种充值都要等待网络探测，切网后丢弃整组链接。
Future<RechargeLinks?> prepareRecharge({
  required Future<String?> Function() prepare,
  String? Function()? destination,
  Future<void> Function() ensureNetwork = NetMode.ensureFresh,
  CampusNetMode Function()? network,
  bool Function()? active,
}) async {
  CampusNetMode mode() => network?.call() ?? NetMode.current;
  for (var attempt = 0; attempt < 2; attempt++) {
    await ensureNetwork();
    if (active?.call() == false) return null;
    final before = mode();
    if (before == CampusNetMode.offline) return null;
    final entry = await prepare();
    if (active?.call() == false) return null;
    final session = DormService.activeSession;
    await ensureNetwork();
    if (mode() != before || session != DormService.activeSession) continue;
    if (entry == null || entry.isEmpty) return null;
    if (destination == null) return (warmup: null, target: entry);
    final target = destination();
    if (target == null || target.isEmpty) return null;
    return (warmup: entry, target: target);
  }
  return null;
}

enum RechargeStep { wait, openTarget, ready, login }

String _path(String path) =>
    path.replaceFirst(RegExp(r'/+$'), '').toLowerCase();

/// 只看真实路由，不能将 targetUrl、loginFrom 或 loginTransit 当作落点。
RechargeStep rechargeStep(
    String finished, String current, String? warmup, String target) {
  final page = Uri.tryParse(finished);
  if (page == null ||
      !page.hasAuthority ||
      (page.scheme != 'http' && page.scheme != 'https') ||
      page != Uri.tryParse(current)) {
    return RechargeStep.wait;
  }
  final goal = Uri.parse(target);
  final path = _path(page.path);
  final hash = _path(page.fragment.split('?').first);
  if ((page.origin == WebVpn.gateway && path == '/login') ||
      (page.origin == CasClient.casBase && path.endsWith('/login'))) {
    return RechargeStep.login;
  }
  if (page.origin != goal.origin) return RechargeStep.wait;
  final goalPath = _path(goal.path);
  // 网关下不同内网站点共享 origin，必须连同加密主机前缀一起匹配。
  final cut =
      goalPath.lastIndexOf(warmup == null ? '/charge-app' : '/campus-card/');
  if (cut < 0) return RechargeStep.wait;
  final prefix = goalPath.substring(0, cut);
  if (path == '$prefix/login' ||
      path == '$prefix/plat/login' ||
      path == '$prefix/charge-app/login' ||
      (path == '$prefix/berserker-base/redirect' &&
          page.queryParameters['type'] == 'login') ||
      ((path == goalPath || path == '$prefix/plat') && hash == '/login') ||
      (path == '$prefix/plat' &&
          page.queryParameters['name']?.toLowerCase() == 'login')) {
    return RechargeStep.login;
  }
  if (warmup == null) {
    // 电费 H5 读取 token 后用 replaceState 清掉查询参数，再路由到 #/pays。
    return (path == goalPath && hash == '/pays') || path == '$goalPath/pays'
        ? RechargeStep.ready
        : RechargeStep.wait;
  }
  if (path == goalPath) return RechargeStep.ready;
  // 登录后也可能落到卡包概览，而非门户首页。
  if (path == '$prefix/campus-card/campuscard' ||
      path == '$prefix/campus-card') {
    return RechargeStep.openTarget;
  }
  final portal = Uri.parse(warmup);
  final base = _path(portal.path);
  if (page.origin == portal.origin &&
      (path == base ||
          path == '$base/logintransit' ||
          path == '$base/shouyeuser' ||
          path == '$base/home')) {
    return RechargeStep.openTarget;
  }
  return RechargeStep.wait;
}

/// SPA 的 onPageFinished 可能早于异步换票，也可能不会在 replaceState 后再触发。
/// 只在首屏轮询。读取布尔结果，票据本身始终留在官方页面内。
Future<RechargeStep> waitForRecharge({
  required RechargeLinks links,
  required Future<String?> Function() currentUrl,
  required Future<bool> Function() pageReady,
  required Future<void> Function(Uri) loadTarget,
  required bool Function() active,
}) async {
  var opened = false;
  while (active()) {
    final url = await currentUrl() ?? '';
    if (!active()) break;
    final step = rechargeStep(url, url, links.warmup, links.target);
    if (step == RechargeStep.login) {
      // SPA 初始化时可能短暂经过登录路由，确认仍停留再换票。
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!active()) break;
      final current = await currentUrl();
      if (active() && current == url) return step;
      continue;
    }
    if ((step == RechargeStep.ready ||
            (step == RechargeStep.openTarget && !opened)) &&
        await pageReady() &&
        active()) {
      final current = await currentUrl();
      if (!active()) break;
      if (current == url) {
        if (step == RechargeStep.ready) return step;
        opened = true;
        await loadTarget(Uri.parse(links.target));
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  return RechargeStep.wait;
}

class _RechargeWebViewPageState extends State<RechargeWebViewPage> {
  WebViewController? _ctl;
  bool _loading = true;
  bool _firstLoad = true;
  bool _interacted = false;
  String? _error;
  int _attempt = 0;
  Timer? _deadline;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void dispose() {
    _deadline?.cancel();
    super.dispose();
  }

  void _fail(String message) {
    _deadline?.cancel();
    setState(() {
      _attempt++;
      _ctl = null;
      _loading = false;
      _firstLoad = false;
      _error = message;
    });
  }

  Future<void> _prepare({bool retry = false}) async {
    if (!mounted || (!retry && _attempt > 0 && _loading)) return;
    final id = ++_attempt;
    bool active() => mounted && id == _attempt;
    final force = retry || _error != null;
    setState(() {
      _ctl = null;
      _firstLoad = true;
      _interacted = false;
      _error = null;
      _loading = true;
    });
    _deadline?.cancel();
    _deadline = Timer(const Duration(seconds: 60), () {
      if (active()) _fail(S.tr('充值页准备失败，请稍后重试'));
    });
    try {
      final fee = widget.feeitemid;
      final links = await prepareRecharge(
        active: active,
        ensureNetwork:
            DormService.debugEnsureNetworkFresh ?? NetMode.ensureFresh,
        prepare: fee == null
            ? () => DormService.cardBagLoginUrl(force: force)
            : () => DormService.rechargeUrlFor(fee, force: force),
        destination: fee == null ? DormService.cardBagRechargeUrl : null,
      );
      if (!active()) return;
      if (links == null) {
        _fail(NetMode.current == CampusNetMode.offline
            ? S.tr('网络不可用，请连接校园网或检查网络后重试')
            : DormService.lastLoginError.isEmpty
                ? S.tr('充值页准备失败，请稍后重试')
                : DormService.lastLoginError);
        return;
      }
      final mode = NetMode.current;
      final session = DormService.activeSession;
      bool valid() =>
          mode == NetMode.current &&
          session != null &&
          session == DormService.activeSession;
      void recover() {
        if (!active()) return;
        if (retry) {
          _fail(S.tr('自动登录未完成，请检查网络后重试'));
        } else {
          _prepare(retry: true);
        }
      }

      if (mode == CampusNetMode.webvpn) {
        final cookies = DormService.vpnCookies;
        // 网关可能调整 cookie 的域名后缀，和会话层按同一前缀识别。
        bool isTicket(String name) => name.startsWith('wengine_vpn_ticket');
        if (!cookies.entries
            .any((e) => isTicket(e.key) && e.value.isNotEmpty)) {
          recover();
          return;
        }
        final cm = WebViewCookieManager();
        for (final e in cookies.entries) {
          if (!active()) return;
          try {
            await cm.setCookie(WebViewCookie(
              name: e.key,
              value: e.value,
              domain: Uri.parse(WebVpn.gateway).host,
              path: '/',
            ));
          } catch (_) {
            if (isTicket(e.key)) {
              recover();
              return;
            }
          }
        }
      }
      if (!active()) return;
      final ctl = WebViewController();
      await ctl.setJavaScriptMode(JavaScriptMode.unrestricted);
      await ctl.setBackgroundColor(Colors.white);
      // 有些接口在首屏绘制后才返回 401。只在用户操作前恢复，付款阶段不自动重开。
      await ctl.setNavigationDelegate(NavigationDelegate(
        onUrlChange: (change) async {
          final url = change.url;
          if (!active() || _firstLoad || _interacted || url == null) return;
          if (rechargeStep(url, url, links.warmup, links.target) !=
              RechargeStep.login) {
            return;
          }
          try {
            if (await ctl.currentUrl() == url && active() && !_interacted) {
              recover();
            }
          } catch (_) {
            // 页面关闭或控制器已替换。
          }
        },
        onPageStarted: (_) {
          if (active() && !_loading) setState(() => _loading = true);
        },
        onPageFinished: (_) {
          if (active() && !_firstLoad) setState(() => _loading = false);
        },
        onWebResourceError: (e) {
          if (active() && e.isForMainFrame == true) {
            _fail(S.tr('充值页准备失败，请稍后重试'));
          }
        },
      ));
      if (!active()) return;
      if (!valid()) {
        recover();
        return;
      }
      setState(() => _ctl = ctl);
      await ctl.loadRequest(Uri.parse(links.warmup ?? links.target));
      final step = await waitForRecharge(
        links: links,
        currentUrl: ctl.currentUrl,
        pageReady: () async {
          final result = await ctl.runJavaScriptReturningResult(fee == null
              ? "document.readyState === 'complete' && !!sessionStorage.getItem('access_token')"
              : "document.readyState === 'complete'");
          return result == true || result == 'true';
        },
        loadTarget: (url) => ctl.loadRequest(url),
        active: () => active() && valid(),
      );
      if (!active()) return;
      if (!valid() || step != RechargeStep.ready) {
        recover();
        return;
      }
      _deadline?.cancel();
      setState(() {
        _loading = false;
        _firstLoad = false;
      });
    } catch (_) {
      if (active()) _fail(S.tr('充值页准备失败，请稍后重试'));
    }
  }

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
          title: Text(S.tr(widget.title),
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
              onPressed: _loading ? null : () => _prepare(),
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
      body: Stack(
        children: [
          if (_ctl case final ctl?)
            IgnorePointer(
              ignoring: _firstLoad,
              child: Listener(
                onPointerDown: (_) => _interacted = true,
                child: WebViewWidget(key: ObjectKey(ctl), controller: ctl),
              ),
            ),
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
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const DeerArt(EmptyArtVariant.offline, size: 76),
                        const SizedBox(height: 10),
                        Text(S.tr('页面加载失败'),
                            style: TextStyle(
                                fontSize: AppTheme.fontTitle,
                                fontWeight: FontWeight.w600,
                                color: context.textPrimary)),
                        const SizedBox(height: 8),
                        Text(
                            _interacted
                                ? S.tr('如果已提交付款，请返回点「手动更新」核对余额，并查看支付记录。已扣款请勿重复充值。')
                                : _error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: AppTheme.fontSmall,
                                color: context.textTertiary)),
                        const SizedBox(height: 16),
                        if (_interacted)
                          FilledButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: Text(S.tr('返回核对余额')),
                          ),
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
