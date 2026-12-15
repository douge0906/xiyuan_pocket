import '../services/brief_prefs.dart';
import '../services/daily_updates.dart';
import '../services/storage_service.dart';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../services/dorm_service.dart';
import '../services/elec_unit.dart';
import '../services/net_mode.dart';
import '../theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/entry_dialog.dart';
import '../widgets/style_chrome.dart';
import '../widgets/empty_state_art.dart';
import '../widgets/card_spending_chart.dart';
// webview_flutter 只有 android / ios 实现，浏览器里没有 WebView：
// web 编译路径走 stub（同名同参，只是永远不会被构造）。
import 'recharge_webview_page_stub.dart'
    if (dart.library.io) 'recharge_webview_page.dart';

/// 今天 / 昨天 / MM-DD。
String dayTagOf(DateTime t) {
  final now = DateTime.now();
  final diff = DateTime(now.year, now.month, now.day)
      .difference(DateTime(t.year, t.month, t.day))
      .inDays;
  if (diff == 0) return '今天';
  if (diff == 1) return '昨天';
  return '${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}';
}

/// `14:32`
String hmOf(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// 一卡通余额详情（2026-10-24）。
///
/// 余额卡片右侧内嵌「充值」按钮；交易明细直接铺在下方（不跳页）。
class CardBalancePage extends StatefulWidget {
  const CardBalancePage({super.key, required this.balance});

  final double? balance;

  @override
  State<CardBalancePage> createState() => _CardBalancePageState();
}

class _CardBalancePageState extends State<CardBalancePage> {
  final _revision = StorageService.accountRevision.value;
  static const int _pageSize = 20;
  /// 一次「查看更多」最多连取几页，省得反复点。
  // Web 每次必须由用户手势开窗，自动连开下一页会被 Safari 拦截。
  static const int _moreBatch = kIsWeb ? 1 : 3;

  final List<CardTxn> _items = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _failed = false;
  bool _requestedHistory = false;
  bool _moreFailed = false;
  bool _updating = false;
  bool _openingRecharge = false;

  /// 当前余额。**必须本地持有**：原先直接用 widget.balance，
  /// 而它只在构造时赋值一次 —— 手动更新后数字永远不会变（2026-10-26 修）。
  double? _balance;
  int _page = 1;
  int _pages = 1;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    _balance = widget.balance;
    _init();
  }

  Future<void> _init() async {
    // 缓存先显示，网络探测只阻塞远端刷新。
    final ensureFresh = DormService.debugEnsureNetworkFresh ?? NetMode.ensureFresh;
    final cached = await DormService.loadTurnoverCache();
    if (!mounted || _revision != StorageService.accountRevision.value) return;
    if (_requestedHistory) return;
    if (cached != null) {
      setState(() {
        _items
          ..clear()
          ..addAll(_dedupe(cached.items));
        _total = cached.total;
        _page = cached.current;
        _pages = cached.pages;
        _loading = false;
      });
    }
    if (kIsWeb) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    // 有缓存就原地刷新，保留列表并更新页码；没有缓存才走首屏加载态。
    // 缓存的 current 已在上面同步到 _page，避免随后请求下一页时再次追加首页。
    // 有缓存时它包含此前已加载的多页记录，必须把第一页当「刷新」而非
    // 普通请求处理；否则 refresh=false 且 page=1 会清空缓存并覆盖列表。
    await ensureFresh();
    if (!mounted || _revision != StorageService.accountRevision.value) return;
    await _fetch(refresh: true);
  }

  /// 返回是否成功；只刷新列表，不负责「加载更多」的按钮态。
  Future<bool> _fetch({bool refresh = false, bool forceRefresh = false}) async {
    // 必须在任何 setState 之前判：`_init()` 里 `await ensureFresh()` 与
    // `await loadTurnoverCache()` 之间有几秒的异步间隙，用户在这期间按返回
    // 就会让下面的 setState 落在已 dispose 的 State 上
    // （`setState() called after dispose()`）。
    if (!mounted || _revision != StorageService.accountRevision.value) return false;
    if (refresh) {
      setState(() {
        _loading = true;
        _failed = false;
        _requestedHistory = true;
        _moreFailed = false;
      });
    }
    final targetPage = refresh ? 1 : _page + 1;
    final res = await DormService.fetchTurnover(
        page: targetPage, size: _pageSize, forceRefresh: forceRefresh);
    if (!mounted || _revision != StorageService.accountRevision.value) return false;
    if (res == null) {
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (refresh) _failed = true;
      });
      return false;
    }
    setState(() {
      _loading = false;
      _failed = false;
      _page = targetPage;
      _pages = res.pages;
      _total = res.total;
      if (refresh || _page == 1) {
        _items
          ..clear()
          ..addAll(_dedupe(res.items));
      } else {
        _items.addAll(_dedupe(res.items, base: _items));
      }
    });
    try {
      await DormService.saveTurnoverCache(CardTurnoverPage(
        items: List<CardTxn>.of(_items),
        total: res.total,
        current: _page,
        pages: _pages,
      ));
    } catch (_) {
      // 浏览器存储已满也应展示本次查询成功的结果。
    }
    return true;
  }

  /// 按「时间 + 摘要 + 地点 + 金额 + 收支方向」去重。
  ///
  /// 服务端分页参数用错时（`pageNum` 恒被忽略）每一页都是同样十条，
  /// 追加后就出现「交易明细重复前十条」。修了参数也不能只靠它 ——
  /// 两条真实流水在同一秒、同一台机器、同样金额是可能的，所以这里只
  /// 在**同一批次内与已加载列表**去重，不改变真实数据的相对顺序。
  static List<CardTxn> _dedupe(List<CardTxn> incoming, {List<CardTxn>? base}) {
    final seen = <String>{};
    for (final t in base ?? _emptyTxns) {
      seen.add(_txnKey(t));
    }
    final out = <CardTxn>[];
    for (final t in incoming) {
      if (seen.add(_txnKey(t))) out.add(t);
    }
    return out;
  }

  static const List<CardTxn> _emptyTxns = <CardTxn>[];

  static String _txnKey(CardTxn t) =>
      '${t.time}|${t.title}|${t.place}|'
      '${t.amountYuan.toStringAsFixed(2)}|${t.isIncome}';

  Future<void> _loadMore() async {
    if (_loading || _updating || _openingRecharge || _loadingMore || _page >= _pages) return;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    var ok = true;
    for (var i = 0; i < _moreBatch && _page < _pages; i++) {
      ok = await _fetch();
      if (!ok || !mounted) break;
    }
    if (kIsWeb && !ok && mounted) {
      await _showSchoolError(DormService.lastLoginError);
    }
    if (!mounted) return;
    setState(() {
      _loadingMore = false;
      _moreFailed = !ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    return StyledPageScaffold(
      appBar: AppBar(
        title: Text(S.tr('一卡通余额'),
            style: TextStyle(fontSize: AppTheme.fontTitle, fontWeight: FontWeight.w600)),
      ),
      body: RefreshIndicator(
        onRefresh: kIsWeb ? _manualUpdate : () => _fetch(refresh: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _balanceCard(context),
            const SizedBox(height: 12),
            _rechargeReminder(context),
            // 消费趋势（明细不足两天时组件自己隐藏，不占位）
            if (_items.isNotEmpty) ...[
              const SizedBox(height: 16),
              CardSpendingChart(items: _items, hasMore: _page < _pages || _items.length < _total),
            ],
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 8),
              child: Row(
                children: [
                  Text(S.tr('交易明细'),
                      style: TextStyle(
                          fontSize: AppTheme.fontBody,
                          fontWeight: FontWeight.w600,
                          color: context.textPrimary)),
                  const Spacer(),
                  if (_items.isNotEmpty)
                    Text(_total > _items.length ? '${_items.length}/$_total 条' : '共 ${_items.length} 条',
                        style: TextStyle(
                            fontSize: AppTheme.fontSmall, color: context.textTertiary)),
                ],
              ),
            ),
            if (kIsWeb && !_requestedHistory && _items.isNotEmpty)
              const Text('上次查询结果，点「手动更新」获取最新流水'),
            if (kIsWeb && _failed && _items.isNotEmpty)
              const Text('更新失败，以下为上次查询结果'),
            _historyCard(context),
            if (kIsWeb && !_loading && (_items.isEmpty || _failed))
              TextButton.icon(
                onPressed: _updating || _openingRecharge ? null : _manualUpdate,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(_failed ? '重新查询' : '查询余额和流水'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _rechargeReminder(BuildContext context) {
    final body = TextStyle(
      fontSize: AppTheme.fontSmall,
      height: 1.5,
      color: context.textSecondary,
    );
    return AppCard(
      radius: AppTheme.radiusLg,
      bordered: true,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.info_outline_rounded, size: 17, color: context.textSecondary),
            const SizedBox(width: 6),
            Text(S.tr('友情提醒'),
                style: TextStyle(
                    fontSize: AppTheme.fontBody,
                    fontWeight: FontWeight.w600,
                    color: context.textPrimary)),
          ]),
          const SizedBox(height: 6),
          Text(
              kIsWeb
                  ? '充值将在新标签页打开，请允许本站弹出窗口。'
                  : S.tr('页面卡顿时，可退出并重新打开 App。'),
              style: body),
          const SizedBox(height: 4),
          Text(
              kIsWeb
                  ? '若付款中断或未显示结果，请返回本页，点「手动更新」核对余额和交易明细。已扣款但未到账时，请勿重复充值。'
                  : S.tr('若提示充值失败或未显示结果，请先重新打开 App，点「手动更新」核对余额和交易明细。已扣款但未到账时，请勿重复充值。'),
              style: body),
        ],
      ),
    );
  }

  Widget _balanceCard(BuildContext context) {
    return AppCard(
      radius: AppTheme.radiusLg,
      bordered: true,
      padding: const EdgeInsets.fromLTRB(18, 18, 14, 18),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(S.tr('电子钱包余额'),
                    style: TextStyle(
                        fontSize: AppTheme.fontSmall, color: context.textTertiary)),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _balance == null
                        ? '¥ --'
                        : '¥ ${_balance!.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                      color: context.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton(
                onPressed:
                    _openingRecharge || _updating || _loadingMore ? null : () => _rechargeCard(context),
                style: _rechargeStyle(context),
                child: Text(_openingRecharge ? '打开中…' : '充值',
                    style: const TextStyle(fontSize: AppTheme.fontBody)),
              ),
              const SizedBox(height: 8),
              manualUpdateButton(context, busy: _updating, onTap: _manualUpdate),
            ],
          ),
        ],
      ),
    );
  }

  Widget _historyCard(BuildContext context) {
    Widget history(Widget child) => AppCard(
          radius: AppTheme.radiusLg,
          bordered: true,
          patchIndex: 1,
          child: child,
        );

    if (_loading) {
      return history(const SizedBox(
        height: 120,
        child: Center(
          child: SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      ));
    }
    if (_items.isEmpty) {
      // 空态也用手绘插画，与全 App 的空状态观感统一。
      return history(Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: AppEmptyState(
          variant: _failed ? EmptyArtVariant.offline : EmptyArtVariant.wallet,
          title: kIsWeb && !_requestedHistory ? '查询交易明细' : (_failed ? '暂时无法获取' : '暂无交易记录'),
          subtitle: kIsWeb && !_requestedHistory ? '点「手动更新」打开学校查询页' : (_failed ? '检查网络后重试' : '有过消费记录后会显示在这里'),
          compact: true,
        ),
      ));
    }

    final children = <Widget>[];
    for (var i = 0; i < _items.length; i++) {
      if (i > 0) {
        children.add(Divider(
            height: 1, indent: 16, endIndent: 16, color: context.borderColor));
      }
      children.add(_historyRow(context, _items[i]));
    }

    return history(Column(children: [...children, _moreFooter(context)]));
  }

  /// 底部：还有更多 → 按钮（带剩余条数 / 失败可重试）；到底 → 一行灰字。
  Widget _moreFooter(BuildContext context) {
    if (_page < _pages) {
      final remain = _total - _items.length;
      final String label;
      if (_loadingMore) {
        label = '加载中…';
      } else if (_moreFailed) {
        label = '加载失败，点击重试';
      } else if (remain > 0) {
        label = '查看更多（还有 $remain 条）';
      } else {
        label = '查看更多';
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Divider(height: 1, color: context.borderColor),
          SizedBox(
            height: 44,
            child: TextButton(
              onPressed: _loadingMore || _updating || _openingRecharge ? null : _loadMore,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  color: _moreFailed
                      ? context.dangerColor
                      : context.actionColor,
                ),
              ),
            ),
          ),
        ],
      );
    }
    if (_items.length >= _pageSize) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(S.tr('没有更多了'),
            style: TextStyle(fontSize: AppTheme.fontSmall, color: context.textTertiary)),
      );
    }
    return const SizedBox.shrink();
  }

  /// 今天 / 昨天 / 10-22（更早只显示月-日）。
  String _dayTag(String raw) {
    final t = DateTime.tryParse(raw);
    return t == null ? '' : dayTagOf(t);
  }

  Widget _historyRow(BuildContext context, CardTxn t) {
    final sign = t.isIncome ? '+' : '-';
    final color = t.isIncome ? context.dangerColor : context.textPrimary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.title.isEmpty ? (t.isIncome ? '充值' : '消费') : t.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: AppTheme.fontBody, color: context.textPrimary),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Text(_dayTag(t.time),
                        style: TextStyle(
                            fontSize: 10, color: context.textTertiary)),
                    const SizedBox(width: 5),
                    Text(_shortTime(t.time),
                        style: TextStyle(
                            fontSize: AppTheme.fontCaption, color: context.textTertiary)),
                    if (_readablePlace(t.place).isNotEmpty) ...[
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(_readablePlace(t.place),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: AppTheme.fontCaption,
                                color: context.textTertiary)),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$sign${t.amountYuan.toStringAsFixed(2)}',
                style: TextStyle(
                    fontSize: AppTheme.fontBody,
                    fontWeight: FontWeight.w600,
                    color: color),
              ),
              if (t.balanceYuan != null) ...[
                const SizedBox(height: 1),
                Text(S.trArgs('余额 {n}', {'n': t.balanceYuan!.toStringAsFixed(2)}),
                    style: TextStyle(
                        fontSize: 10, color: context.textTertiary)),
              ],
            ],
          ),
        ],
      ),
    );
  }

  /// 只保留时间部分：`2026-10-24 12:10:53` → `12:10`。
  String _shortTime(String raw) {
    final i = raw.indexOf(' ');
    if (i < 0) return raw;
    final time = raw.substring(i + 1);
    return time.length >= 5 ? time.substring(0, 5) : time;
  }

  /// 地点可读化：已知机位前缀映射成地点名；纯机位号不展示。
  static const Map<String, String> _placeNames = {
    // '55': '第一食堂',  ← 需要真实对照表时在此补充
  };

  String _readablePlace(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return '';
    final head = t.split('-').first;
    final name = _placeNames[head];
    if (name != null) return name;
    // 形如 55-028 的纯机位号：不展示，避免干扰
    if (RegExp(r'^\d+-\d+$').hasMatch(t)) return '';
    return t;
  }

  /// 手动更新：强制重探内网路径（校园网 / 校外网关）+ **重拉余额** + 重拉明细。
  ///
  /// 注意 [_fetch] 只刷交易明细、不碰余额 —— 余额要在这里单独查，
  /// 否则点了按钮只有列表在动、数字纹丝不动（2026-10-26 用户反馈）。
  Future<void> _manualUpdate() async {
    final account = StorageService.accountRevision.value;
    if (_updating || _loadingMore || _openingRecharge) return;
    setState(() => _updating = true);
    // Web 流水需要在点击时打开窗口，不能等余额请求结束后再开。
    final webHistory = kIsWeb ? _fetch(refresh: true, forceRefresh: true) : null;
    try {
      // 先用当前网络模式查（通常 1~2 秒）；只有网络类失败才重探 ——
      // 无脑 probe(force) 每次要 2~6 秒，是「点更新像卡住」的主因。
      var res = await DormService.fetchCardBalanceDetailed().timeout(
        const Duration(seconds: 30),
        onTimeout: () => const CardQueryResult(reason: '更新超时，请稍后重试'),
      );
      if (!kIsWeb && res.balance == null && _isTransient(res.reason)) {
        await NetMode.probe(force: true);
        if (!mounted) return;
        res = await DormService.fetchCardBalanceDetailed().timeout(
          const Duration(seconds: 30),
          onTimeout: () => const CardQueryResult(reason: '更新超时，请稍后重试'),
        );
      }
      if (!mounted) return;
      if (res.balance != null) {
        try {
          if (account != StorageService.accountRevision.value) return;
        await DormService.saveCardCache(res.balance!);
        if (account != StorageService.accountRevision.value) return;
        } catch (_) {
          // 即使缓存写入失败也要显示学校返回的新余额。
        }
        if (!mounted) return;
        setState(() => _balance = res.balance);
      } else {
        // 静默失败最坑：明确告诉用户这次没拿到数
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(res.reason ?? '更新失败，请重试')),
        );
      }
      final updated = webHistory != null
          ? await webHistory
          : await _fetch(refresh: true)
              .timeout(const Duration(seconds: 30), onTimeout: () => false);
      if (kIsWeb && !updated && mounted) {
        await _showSchoolError(DormService.lastLoginError);
      }
    } finally {
      // 超时路径也必须把指标复位，否则界面一直停在「更新中」
      if (mounted) {
        setState(() {
          _updating = false;
          _loading = false;
        });
      }
    }
  }

  Future<void> _showSchoolError(String reason) async {
    var message = reason.isEmpty ? '交易明细未更新，请重试' : reason;
    final captcha = DormService.webCaptchaB64;
    if (captcha != null && captcha.isNotEmpty && reason.contains('验证码')) {
      // 第一次开窗已结束。人工验证后由用户再次点击，不擅自弹出或重试充值。
      try {
        final bytes = base64Decode(captcha);
        var code = '';
        final answer = await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => EntryDialog(
            title: '学校登录验证',
            action: '验证',
            pinActionAboveKeyboard: true,
            onSave: () {
              if (code.isNotEmpty) Navigator.of(ctx).pop(code);
            },
            children: [
              Image.memory(bytes, height: 64,
                  errorBuilder: (_, __, ___) => const Text('验证码已失效，请关闭后重试')),
              TextField(
                autofocus: true,
                autocorrect: false,
                decoration: const InputDecoration(labelText: '验证码'),
                onChanged: (value) => code = value.trim(),
                onSubmitted: (value) {
                  if (value.trim().isNotEmpty) Navigator.of(ctx).pop(value.trim());
                },
              ),
            ],
          ),
        );
        if (answer == null || !mounted) return;
        message = await DormService.submitWebCaptcha(answer) ?? '验证成功，请再次点击刚才的按钮';
      } catch (_) {
        message = '验证码已失效，请重试';
      } finally {
        DormService.cancelWebCaptcha();
      }
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _rechargeCard(BuildContext context) async {
    if (_openingRecharge) return;
    setState(() => _openingRecharge = true);
    try {
      if (kIsWeb) {
        // 浏览器里没有 WebView：由桥页现拼「预热地址 + 充值页地址」，并在同一个
        // 命名窗口里依次打开（详见 lib/services/dorm_bridge.dart）。
        // ⚠️ 这条调用必须排在**任何 await 之前** —— 它内部第一条语句就是开窗，
        // 弹窗拦截只看用户手势还在不在。
        final err = await DormService.openWebCardRecharge();
        if (!context.mounted) return;
        if (err != null) {
          await _showSchoolError(err);
        }
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const RechargeWebViewPage.card(),
        ),
      );
    } finally {
      if (mounted) setState(() => _openingRecharge = false);
    }
  }
}

/// 电费详情：余额 + 剩余电量，支持「元 / 度」切换（先做展示切换）。
class ElectricityPage extends StatefulWidget {
  const ElectricityPage({super.key, required this.info, required this.dorm});

  final ElectricityInfo? info;
  final DormInfo dorm;

  @override
  State<ElectricityPage> createState() => _ElectricityPageState();
}

class _ElectricityPageState extends State<ElectricityPage> {
  bool _showKwh = false;
  bool _recordsExpanded = false;
  bool _updating = false;
  bool _openingRecharge = false;

  /// 当前展示的电费数据（手动更新会替换它，所以不能直接用 widget.info）。
  ElectricityInfo? _info;

  /// 当前宿舍。**可变**：用户可能在别的页改了宿舍，
  /// 直接用 `_dorm` 会一直查旧房间（2026-10-26 反馈「手动更新也没用」）。
  late DormInfo _dorm;
  List<({DateTime time, double balance, double? kwh})> _points = const [];

  @override
  void initState() {
    super.initState();
    _info = widget.info;
    _dorm = widget.dorm;
    ElecUnitStore.load().then((_) {
      if (!mounted) return;
      setState(() => _showKwh = ElecUnitStore.unit.value == ElecUnit.kwh);
    });
    final initialDorm = _dorm;
    DormService.loadElecPoints(dorm: initialDorm).then((v) {
      if (!mounted || initialDorm != _dorm || _updating) return;
      setState(() => _points = v);
    });
  }

  /// 手动更新：重探内网路径 → 重查电费 → 补一条查询记录 → 重读记录列表。
  Future<void> _manualUpdate() async {
    final account = StorageService.accountRevision.value;
    if (_updating) return;
    setState(() => _updating = true);
    try {
      // 先重读宿舍：用户可能刚在「我的」页改过，这里必须跟上
      final latest = kIsWeb ? DormStore.current.value : await DormStore.load();
      if (latest != null && latest.display != _dorm.display) {
        if (!mounted) return;
        setState(() {
          _dorm = latest;
          _points = const [];
          _info = null; // 换房间后旧数据立即作废
        });
      }

      var fresh = kIsWeb ? await DormService.query(_dorm) : await DormService.query(_dorm).timeout(
        const Duration(seconds: 30),
        onTimeout: () => null,
      );
      if (fresh == null && !kIsWeb) {
        // 可能是网络模式刚变（如从校外回到校园网），重探一次再试
        await NetMode.probe(force: true);
        fresh = await DormService.query(_dorm).timeout(
          const Duration(seconds: 30),
          onTimeout: () => null,
        );
      }
      if (fresh != null) {
        if (account != StorageService.accountRevision.value) return;
        await DormService.saveElecCache(fresh, _dorm);
        if (account != StorageService.accountRevision.value) return;
        if (fresh.balance != null) {
          await DormService.saveElecPoint(fresh.balance!,
              kwh: fresh.kwh, dorm: _dorm);
        }
      } else if (mounted) {
        // 静默失败最坑：这次没拿到数也要说一声
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(DormService.lastLoginError.isEmpty
                  ? '更新失败，请检查网络后重试'
                  : DormService.lastLoginError)),
        );
      }
      final pts = await DormService.loadElecPoints(dorm: _dorm);
      if (!mounted) return;
      setState(() {
        if (fresh != null) _info = fresh;
        _points = pts;
      });
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final value = _showKwh ? info?.kwh : info?.balance;
    final unit = _showKwh ? '度' : '元';

    return StyledPageScaffold(
      appBar: AppBar(
        title: Text(S.tr('电费余额'),
            style: TextStyle(fontSize: AppTheme.fontTitle, fontWeight: FontWeight.w600)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          AppCard(
            radius: AppTheme.radiusLg,
            bordered: true,
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_dorm.buildingName} ${_dorm.room}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: AppTheme.fontSmall, color: context.textTertiary),
                      ),
                      const SizedBox(height: 8),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          value == null
                              ? '--'
                              : '${value.toStringAsFixed(2)} $unit',
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                            color: context.textPrimary,
                          ),
                        ),
                      ),
                      if (info != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          // 449/450 片区**不下发电量**（只有金额），
                          // 不能拿 0 兜底——那会显示成「剩余 0.00 度」，纯误导。
                          _showKwh
                              ? (info.balance == null
                                  ? '暂无金额'
                                  : '约 ¥ ${info.balance!.toStringAsFixed(2)}')
                              : (info.kwh == null
                                  ? '该片区仅提供金额'
                                  : '剩余 ${info.kwh!.toStringAsFixed(2)} 度'),
                          style: TextStyle(
                              fontSize: AppTheme.fontSmall, color: context.textTertiary),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    FilledButton(
                      onPressed: _openingRecharge ? null : _recharge,
                      style: _rechargeStyle(context),
                      child: Text(_openingRecharge ? '打开中…' : '充值',
                          style: const TextStyle(fontSize: AppTheme.fontBody)),
                    ),
                    const SizedBox(height: 8),
                    manualUpdateButton(context,
                        busy: _updating, onTap: _manualUpdate),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (kIsWeb)
            const Text('点「手动更新」查询余额。查询页会自动关闭，充值请在新标签页完成。'),
          Text(S.tr('缴费后没看到结果？先点「手动更新」核对电费余额，再查看支付记录。已扣款请勿重复缴费。'),
              style: TextStyle(
                  fontSize: AppTheme.fontSmall, height: 1.5, color: context.textSecondary)),
          const SizedBox(height: 16),
          _section(context, [
            _unitRow(context),
          ]),
          if (ElectricityEstimate.from(_points, DateTime.now()) case final estimate?) ...[
            const SizedBox(height: 12),
            FutureBuilder<BriefPrefs>(future:BriefPrefs.load(),builder:(context,snap){
              final n=snap.data?['elec']??0;
              final low=n>0&&estimate.point.balance<=n;
              return Text([
              if (low) '电费余额偏低（≤$n 元）',
              estimate.forecast,
              '截至 ${updateTime(estimate.point.time)}',
            ].join(' · '), style: TextStyle(
              color: low ? context.dangerColor : context.textSecondary,
              height: 1.5, fontSize: AppTheme.fontSmall));}),
          ],
          if (_points.length >= 2) ...[
            const SizedBox(height: 16),
            _trendCard(context),
          ],
          if (_points.isNotEmpty) ...[
            const SizedBox(height: 16),
            _recordsCard(context),
          ],
        ],
      ),
    );
  }

  /// 查询记录：最近 8 条，可展开全部（最多 60 条）。
  Widget _recordsCard(BuildContext context) {
    final all = _records;
    if (all.isEmpty) return const SizedBox.shrink();
    final shown =
        _recordsExpanded || all.length <= 8 ? all : all.take(8).toList();

    final rows = <Widget>[];
    for (var i = 0; i < shown.length; i++) {
      if (i > 0) {
        rows.add(Divider(
            height: 1, indent: 16, endIndent: 16, color: context.borderColor));
      }
      rows.add(_recordRow(context, shown[i]));
    }

    return AppCard(
      radius: AppTheme.radiusLg,
      bordered: true,
      patchIndex: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
            child: Row(
              children: [
                Text(S.tr('查询记录'),
                    style: TextStyle(
                        fontSize: AppTheme.fontBody,
                        fontWeight: FontWeight.w600,
                        color: context.textPrimary)),
                const Spacer(),
                Text(S.trArgs('共 {n} 次', {'n': all.length}),
                    style: TextStyle(
                        fontSize: AppTheme.fontSmall, color: context.textTertiary)),
              ],
            ),
          ),
          ...rows,
          if (all.length > 8) ...[
            Divider(height: 1, color: context.borderColor),
            SizedBox(
              height: 44,
              child: TextButton(
                onPressed: () =>
                    setState(() => _recordsExpanded = !_recordsExpanded),
                child: Text(
                  _recordsExpanded
                      ? '收起'
                      : '查看更多（还有 ${all.length - 8} 条）',
                  style: TextStyle(fontSize: AppTheme.fontSmall, color: context.actionColor),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 度/元 换算比（本次查询的「剩余电量 ÷ 余额」）。
  ///
  /// 老快照只存了元、没存度数（度数字段是后来才加的），靠它把历史记录也换算成度，
  /// 否则切到「度」时老记录会整片退回元、看起来像没生效。
  double? get _kwhPerYuan {
    // 🔴 2026-11-04 审查 P1：这里原来读 `widget.info`，而 `_manualUpdate()`
    //    成功后会 `_info = fresh`（见本文件 `_manualUpdate` 的 setState）。
    //    于是用户进页面 → 手动更新拿到新「剩余电量/余额」→ 切到「度」时，
    //    历史记录仍按**进页面那一刻**的旧比率换算。学校电价调过
    //    （`defaultUnitPrice = 0.54` 就是兜底值），旧比率算出的度数会整段
    //    成比例偏差，且肉眼看不出是错的。必须跟 `_info` 走。
    final b = _info?.balance;
    final k = _info?.kwh;
    if (b == null || k == null || b <= 0 || k <= 0) return null;
    return k / b;
  }

  /// 按时间倒序，并算出相对上一次的变化量（单位跟随当前「元 / 度」设置）。
  List<_ElecRecord> get _records {
    final pts = _points;
    final useKwh = _showKwh;
    final rate = _kwhPerYuan;
    final out = <_ElecRecord>[];
    for (var i = 0; i < pts.length; i++) {
      // 优先用快照自带的度数；没有就按本次单价换算；都换不出来才退回元
      final curK = pts[i].kwh ?? (rate == null ? null : pts[i].balance * rate);
      final pk = i == 0 ? null : pts[i - 1].kwh;
      final prevK =
          pk ?? (rate == null || i == 0 ? null : pts[i - 1].balance * rate);
      // 首条没有「上一次」，只要当前有度数就按度显示；缺度数则整行退回元
      final canKwh = useKwh && curK != null && (i == 0 || prevK != null);
      double cur;
      double? prev;
      if (canKwh) {
        cur = curK;
        prev = i == 0 ? null : prevK;
      } else {
        cur = pts[i].balance;
        prev = i == 0 ? null : pts[i - 1].balance;
      }
      out.add(_ElecRecord(
        time: pts[i].time,
        value: cur,
        unit: canKwh ? '度' : '元',
        delta: prev == null ? null : cur - prev,
      ));
    }
    return out.reversed.toList();
  }

  Widget _recordRow(BuildContext context, _ElecRecord r) {
    final d = r.delta;
    final String deltaText;
    final Color deltaColor;
    if (d == null) {
      deltaText = '首次记录';
      deltaColor = context.textTertiary;
    } else if (d.abs() < 0.005) {
      deltaText = '持平';
      deltaColor = context.textTertiary;
    } else if (d > 0) {
      deltaText = '+${d.toStringAsFixed(2)}';
      deltaColor = context.dangerColor;
    } else {
      deltaText = d.toStringAsFixed(2);
      deltaColor = context.textPrimary;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  r.unit == '度'
                      ? '${r.value.toStringAsFixed(2)} 度'
                      : '¥ ${r.value.toStringAsFixed(2)}',
                  style: TextStyle(fontSize: AppTheme.fontSmall, color: context.textPrimary),
                ),
                const SizedBox(height: 1),
                Row(
                  children: [
                    Text(dayTagOf(r.time),
                        style: TextStyle(
                            fontSize: 10, color: context.textTertiary)),
                    const SizedBox(width: 5),
                    Text(hmOf(r.time),
                        style: TextStyle(
                            fontSize: AppTheme.fontCaption, color: context.textTertiary)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(deltaText,
              style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  fontWeight: FontWeight.w600,
                  color: deltaColor)),
        ],
      ),
    );
  }

  Future<void> _recharge() async {
    if (_openingRecharge) return;
    setState(() => _openingRecharge = true);
    try {
      if (kIsWeb) {
        // 浏览器里没有 WebView：由桥页现拼充值页地址，并在同一个命名窗口里打开。
        // ⚠️ 必须排在**任何 await 之前**（内部第一条语句就是开窗，弹窗拦截看手势）。
        final err = await DormService.openWebElecRecharge(_dorm.feeitemid);
        if (!mounted) return;
        if (err != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(err)));
        }
        return;
      }
      final feeitemid = _dorm.feeitemid;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RechargeWebViewPage.electricity(feeitemid: feeitemid),
        ),
      );
    } finally {
      if (mounted) setState(() => _openingRecharge = false);
    }
  }

  /// 设置项：显示单位（元 / 度）。
  Widget _unitRow(BuildContext context) {
    return InkWell(
      onTap: () {
        final next = !_showKwh;
        setState(() => _showKwh = next);
        ElecUnitStore.set(next ? ElecUnit.kwh : ElecUnit.yuan);
      },
      child: SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Icon(Icons.straighten_rounded,
                  size: 20, color: context.actionColor),
              const SizedBox(width: 12),
              Text(S.tr('显示单位'),
                  style: TextStyle(fontSize: AppTheme.fontBody, color: context.textPrimary)),
              const Spacer(),
              Text(_showKwh ? '度' : '元',
                  style: TextStyle(fontSize: AppTheme.fontSmall, color: context.textTertiary)),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, size: 18, color: context.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _section(BuildContext context, List<Widget> children) {
  return AppCard(
    radius: AppTheme.radiusLg,
    bordered: true,
    patchIndex: 1,
    child: Column(children: children),
  );
}

/// 电费查询记录的一行（当时余额 + 相对上一次的变化量）。
class _ElecRecord {
  const _ElecRecord({
    required this.time,
    required this.value,
    required this.unit,
    this.delta,
  });

  final DateTime time;

  /// 当时的值：元或度，取决于 [unit]。
  final double value;
  final String unit;
  final double? delta;
}

ButtonStyle _rechargeStyle(BuildContext context) {
  // 经典模式保留黑色按钮，其他套件沿用各自主题的前景、底色和形状。
  final classic = context.designStyle.isClassic;
  return FilledButton.styleFrom(
    backgroundColor: classic ? const Color(0xFF111111) : null,
    foregroundColor: classic ? Colors.white : null,
    minimumSize: const Size(72, 36),
    padding: const EdgeInsets.symmetric(horizontal: 18),
    shape: classic
        ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))
        : null,
  );
}

/// 充值按钮下方的「手动更新」次要按钮（两个详情页共用）。
///
/// 描边样式，不抢充值的主视觉；更新中禁用并显示「更新中」。
Widget manualUpdateButton(
  BuildContext context, {
  required bool busy,
  required VoidCallback onTap,
}) {
  return SizedBox(
    width: 72,
    height: 32,
    child: OutlinedButton(
      onPressed: busy ? null : onTap,
      style: OutlinedButton.styleFrom(
        padding: EdgeInsets.zero,
        foregroundColor: context.actionColor,
        side: BorderSide(color: context.borderColor),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(busy ? '更新中' : '手动更新',
            style: const TextStyle(fontSize: AppTheme.fontSmall)),
      ),
    ),
  );
}

/// 这类失败值得「重探网络后重试」；密码错、无卡账号等确定性问题重试没意义。
bool _isTransient(String? reason) {
  if (reason == null) return true;
  return reason.contains('网络') ||
      reason.contains('超时') ||
      reason.contains('查询失败') ||
      reason.contains('VPN');
}


/// 余额趋势卡（最近 30 个点）。
class _TrendCardPainter extends CustomPainter {
  _TrendCardPainter({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final minV = values.reduce((a, b) => a < b ? a : b);
    final maxV = values.reduce((a, b) => a > b ? a : b);
    final span = (maxV - minV).abs() < 0.01 ? 1.0 : (maxV - minV);

    final dx = size.width / (values.length - 1);
    // 上下各留 6px：否则最高点落在 y=0，末点圆点被裁掉一半
    const padY = 6.0;
    final usableH = size.height - padY * 2;
    final pts = <Offset>[
      for (var i = 0; i < values.length; i++)
        Offset(i * dx, padY + usableH - (values[i] - minV) / span * usableH),
    ];

    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }

    final fill = Path.from(path)
      ..lineTo(pts.last.dx, size.height)
      ..lineTo(pts.first.dx, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.18), color.withValues(alpha: 0.02)],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawCircle(pts.last, 3.2, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _TrendCardPainter old) =>
      old.values != values || old.color != color;
}

extension on _ElectricityPageState {
  String _md(DateTime d) => '${d.month}/${d.day}';

  Widget _trendCard(BuildContext context) {
    final pts = _points.length > 30
        ? _points.sublist(_points.length - 30)
        : _points;
    final values = [for (final p in pts) p.balance];
    final minV = values.reduce((a, b) => a < b ? a : b);
    final maxV = values.reduce((a, b) => a > b ? a : b);

    return AppCard(
      radius: AppTheme.radiusLg,
      bordered: true,
      patchIndex: 2,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(S.tr('余额趋势'),
                  style: TextStyle(
                      fontSize: AppTheme.fontBody,
                      fontWeight: FontWeight.w600,
                      color: context.textPrimary)),
              const Spacer(),
              Text(S.trArgs('近 {n} 次', {'n': pts.length}),
                  style: TextStyle(
                      fontSize: AppTheme.fontSmall, color: context.textTertiary)),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 92,
            width: double.infinity,
            child: CustomPaint(
              painter: _TrendCardPainter(
                values: values,
                color: context.actionColor,
              ),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 6,
              runSpacing: 4,
              children: [
                Text('${_md(pts.first.time)} - ${_md(pts.last.time)}',
                    style: TextStyle(
                        fontSize: AppTheme.fontCaption, color: context.textTertiary)),
                Text(
                    '最低 ¥${minV.toStringAsFixed(2)} · 最高 ¥${maxV.toStringAsFixed(2)}',
                    style: TextStyle(
                        fontSize: AppTheme.fontCaption, color: context.textTertiary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
