import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../services/app_locale.dart';
import '../../services/cainiao/cainiao_client.dart';
import '../../services/cainiao/cainiao_login.dart';
import '../../services/cainiao/cainiao_models.dart';
import '../../services/cainiao/cainiao_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_card.dart';
import '../../widgets/entry_dialog.dart';
import '../../widgets/code128_view.dart';
import '../../widgets/service_icon.dart';
import '../../widgets/state_views.dart';
import '../../widgets/style_chrome.dart';

/// 菜鸟驿站（淘宝）取件页。
///
/// 只服务一个场景：学校里的淘宝菜鸟驿站。登录一次淘宝，之后能看自己名下
/// 的待取包裹与取件码，以及在门口亮身份码（默认条形码，可切二维码）。
class CainiaoPage extends StatefulWidget {
  const CainiaoPage({super.key});

  @override
  State<CainiaoPage> createState() => _CainiaoPageState();
}

class _CainiaoPageState extends State<CainiaoPage> {
  static const String _logoAsset = 'assets/images/cainiao_logo.png';

  Map<String, String>? _jar;
  CainiaoClient? _client;
  Map<String, String> _meta = const {};
  List<CainiaoStation> _stations = const [];
  /// 本机已标记「已取件并移除」的运单号（归一化大写），这些包裹不再展示。
  Set<String> _removed = <String>{};
  bool _booting = true;
  bool _loading = false;
  String? _error;
  String? _notice;

  /// 提示条是否以告警色显示（仅补码/网络等异常为 true，过程提示保持普通色）。
  bool _noticeWarn = false;
  bool _needActivate = false;
  int _tab = 0;

  /// 运单号搜索关键词；为空时展示全部包裹。
  String _query = '';
  final TextEditingController _searchController = TextEditingController();

  /// 身份码展示形态：默认条形码（Code 128），可切二维码。
  bool _barcodeMode = true;

  CainiaoIdentity? _identity;
  String? _identityError;
  bool _identityLoading = false;
  Timer? _ticker;
  /// 正在补全取件码的运单号（归一化），只给对应卡片显示转圈。
  final Set<String> _resolving = <String>{};

  /// 入库照片请求头：随登录态（_jar）缓存，避免每次 build 新建 Map。
  Map<String, String>? _imageHeadersCache;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  // ----------------------------------------------------------- 会话与数据

  Future<void> _boot() async {
    final jar = await CainiaoStore.loadCookies();
    if (!mounted) return;
    if (jar == null || jar.isEmpty) {
      setState(() => _booting = false);
      return;
    }
    final meta = await CainiaoStore.loadMeta();
    final cached = await CainiaoStore.loadPackages(allowStale: true);
    final removed = await CainiaoStore.loadRemoved();
    if (!mounted) return;
    setState(() {
      _jar = jar;
      _client = CainiaoClient(jar);
      _imageHeadersCache = _headersFor(jar);
      _meta = meta;
      _removed = removed;
      _stations = _stationsFromCache(cached);
      _booting = false;
    });
    await _loadPackages(silent: _stations.isNotEmpty);
    if (_tab == 1) unawaited(_loadIdentity());
  }

  List<CainiaoStation> _stationsFromCache(List<Map<String, dynamic>>? rows) {
    if (rows == null || rows.isEmpty) return const [];
    final byKey = <String, List<CainiaoParcel>>{};
    final names = <String, String>{};
    final addrs = <String, String>{};
    for (final row in rows) {
      final p = CainiaoParcel.fromJson(row);
      final key = p.stationId.isNotEmpty ? p.stationId : p.stationName;
      if (key.isEmpty) continue;
      byKey.putIfAbsent(key, () => []).add(p);
      names[key] = p.stationName;
      addrs[key] = (row['stationAddress'] ?? '').toString();
    }
    return [
      for (final e in byKey.entries)
        CainiaoStation(
          name: names[e.key] ?? '',
          address: addrs[e.key] ?? '',
          parcels: e.value,
        ),
    ];
  }

  Future<void> _loadPackages({bool silent = false}) async {
    final client = _client;
    if (client == null) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
        _notice = null;
        _noticeWarn = false;
        _needActivate = false;
      });
    }
    try {
      final stations = await client.fetchStations();
      final rows = [
        for (final s in stations)
          for (final p in s.parcels)
            {...p.toJson(), 'stationAddress': s.address},
      ];
      await CainiaoStore.savePackages(rows);
      await CainiaoStore.saveCookies(client.jar);
      _imageHeadersCache = _headersFor(client.jar);
      // 请求返回期间可能已退出登录或换了账号，旧结果直接丢弃。
      if (!mounted || !identical(_client, client)) return;
      setState(() {
        _stations = stations;
        _loading = false;
        _error = null;
        _notice = null;
        _noticeWarn = false;
        _needActivate = false;
      });
    } on CainiaoException catch (e) {
      if (!mounted || !identical(_client, client)) return;
      if (e.needsLogin) {
        await _expireSession('淘宝登录已失效，请重新登录');
        return;
      }
      if (e.kind == CainiaoErrorKind.needActivate) {
        setState(() {
          _loading = false;
          _needActivate = true;
          _error = null;
        });
        return;
      }
      setState(() {
        _loading = false;
        _error = silent ? null : _messageOf(e);
        _notice = silent ? _messageOf(e) : null;
        _noticeWarn = false;
      });
    } catch (_) {
      if (!mounted || !identical(_client, client)) return;
      setState(() {
        _loading = false;
        _error = silent ? null : '网络连接失败，请稍后重试';
        _notice = silent ? '网络连接失败，当前显示上次缓存' : null;
        _noticeWarn = false;
      });
    }
  }

  String _messageOf(CainiaoException e) => switch (e.kind) {
        CainiaoErrorKind.network => '网络连接失败，请稍后重试',
        CainiaoErrorKind.sessionExpired => '淘宝登录已失效，请重新登录',
        CainiaoErrorKind.rateLimited => '操作过于频繁，请稍后再试',
        CainiaoErrorKind.needActivate => '还需激活菜鸟驿站，请先到手机淘宝激活',
        CainiaoErrorKind.gatewayBlocked => '暂时读不到菜鸟数据，请稍后再试',
        CainiaoErrorKind.parse => e.message,
      };

  Future<void> _expireSession(String message) async {
    await CainiaoStore.clear();
    if (!mounted) return;
    _resetSession(notice: message);
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.tr('确定退出登录？')),
        content: Text(
          S.tr('退出后将清除本机保存的淘宝登录态，需要重新登录才能查看包裹与身份码。'),
          style: TextStyle(fontSize: AppTheme.fontSmall, height: 1.6, color: ctx.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(S.tr('取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(S.tr('退出登录')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await CainiaoStore.clear();
    if (!mounted) return;
    _resetSession();
  }

  /// 清空会话相关的全部页面状态：停秒表、切回包裹页、清掉身份码与搜索。
  void _resetSession({String? notice}) {
    _ticker?.cancel();
    _ticker = null;
    _resolving.clear();
    setState(() {
      _jar = null;
      _client = null;
      _imageHeadersCache = null;
      _meta = const {};
      _stations = const [];
      _removed = <String>{};
      _identity = null;
      _identityError = null;
      _identityLoading = false;
      _loading = false;
      _error = null;
      _notice = notice;
      _noticeWarn = notice != null;
      _needActivate = false;
      _tab = 0;
      _query = '';
      _searchController.clear();
    });
  }

  // ----------------------------------------------------------- 登录

  /// 登录前提醒：本功能纯本地解析，不经过任何第三方服务器。
  Future<bool> _showLocalNotice() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.tr('登录前请了解')),
        content: Text(
          S.tr('本功能纯本地运行，不经过任何第三方服务器。\n\n'
              '登录使用淘宝官方短信验证码，仅用于读取你本人名下的菜鸟驿站包裹与身份码；'
              '淘宝登录态只保存在本机，退出登录会立即清除。'),
          style: TextStyle(
            fontSize: AppTheme.fontSmall,
            height: 1.6,
            color: ctx.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(S.tr('取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(S.tr('继续登录')),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _openLogin() async {
    if (!await _showLocalNotice()) return;
    if (!mounted) return;
    final client = CainiaoLoginClient();
    final result = await showDialog<_LoginOutcome>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _LoginDialog(login: client),
    );
    if (result != null && result.riskUrl != null && mounted) {
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => _RiskWebViewPage(
            url: result.riskUrl!,
            login: client,
          ),
        ),
      );
      if (saved == true && client.hasSession) {
        await _completeLogin(client, result.phone);
        return;
      }
      client.dispose();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.tr('登录还没有完成，可以再试一次'))),
      );
      return;
    }
    if (result != null &&
        result.stage == CainiaoLoginStage.done &&
        client.hasSession) {
      await _completeLogin(client, result.phone);
      return;
    }
    client.dispose();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.tr('登录没有成功，请重试'))),
    );
  }

  /// 保存登录态并切换到已登录界面，再拉取一次包裹。
  Future<void> _completeLogin(CainiaoLoginClient client, String phone) async {
    final tail = phone.length >= 4 ? phone.substring(phone.length - 4) : phone;
    final meta = <String, String>{'mobileTail': tail};
    await CainiaoStore.saveCookies(client.cookies);
    await CainiaoStore.saveMeta(meta);
    client.dispose();
    if (!mounted) return;
    final jar = await CainiaoStore.loadCookies() ?? const <String, String>{};
    setState(() {
      _jar = jar;
      _client = CainiaoClient(jar);
      _imageHeadersCache = _headersFor(jar);
      _meta = meta;
      _notice = null;
      _noticeWarn = false;
      _error = null;
      _needActivate = false;
      _tab = 0;
      _stations = const [];
      _identity = null;
      _identityError = null;
      _identityLoading = false;
      _resolving.clear();
      _removed = <String>{};
      _query = '';
      _searchController.clear();
    });
    await _loadPackages();
  }

  // ----------------------------------------------------------- 身份码

  Future<void> _loadIdentity() async {
    final client = _client;
    if (client == null || _identityLoading) return;
    if (!mounted) return;
    setState(() {
      _identityLoading = true;
      _identityError = null;
    });
    try {
      final code = await client.fetchIdentityCode();
      if (!mounted || !identical(_client, client)) return;
      setState(() {
        _identity = CainiaoIdentity(code: code, fetchedAt: DateTime.now());
        _identityLoading = false;
        _identityError = null;
        _imageHeadersCache = _headersFor(client.jar);
      });
      if (_tab == 1) _startTicker();
    } on CainiaoException catch (e) {
      if (!mounted || !identical(_client, client)) return;
      if (e.needsLogin) {
        await _expireSession('淘宝登录已失效，请重新登录');
        return;
      }
      // 失败时把旧码清掉，避免秒表每秒拿过期码重复请求。
      setState(() {
        _identity = null;
        _identityLoading = false;
        _identityError = _messageOf(e);
      });
    } catch (_) {
      if (!mounted || !identical(_client, client)) return;
      setState(() {
        _identity = null;
        _identityLoading = false;
        _identityError = '网络连接失败，请稍后重试';
      });
    }
  }

  /// 秒表只在身份码页可见时运行：每秒只刷新倒计时，过期后自动换码一次。
  void _startTicker() {
    _ticker?.cancel();
    _ticker = null;
    if (_tab != 1 || _identity == null) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _tab != 1 || _identity == null) return;
      if (_identity!.expired) {
        if (!_identityLoading) unawaited(_loadIdentity());
      } else {
        setState(() {});
      }
    });
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  // ----------------------------------------------------------- 交互

  Future<void> _copyCode(CainiaoParcel parcel) async {
    if (!parcel.hasPickupCode) return;
    await Clipboard.setData(ClipboardData(text: parcel.pickupCode));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.trArgs('已复制取件码 {t}', {'t': parcel.pickupCode}))),
    );
  }

  Future<void> _copyWaybill(CainiaoParcel parcel) async {
    final waybill = parcel.waybillNo.trim();
    if (waybill.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: waybill));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.trArgs('已复制运单号 {t}', {'t': waybill}))),
    );
  }

  Future<void> _resolveCode(CainiaoParcel parcel) async {
    final client = _client;
    if (client == null) return;
    final key = parcel.normalizedWaybill;
    if (!_resolving.add(key)) return;
    setState(() {
      _notice = '正在补全取件码…';
      _noticeWarn = false;
    });
    try {
      final code = await client.resolvePickupCode(parcel.waybillNo);
      if (!mounted || !identical(_client, client)) return;
      if (code == null || code.isEmpty) {
        setState(() {
          _notice = '取件码还没出来，请稍后再试';
          _noticeWarn = true;
        });
        return;
      }
      // 重新按运单号定位，避免 await 期间列表刷新导致下标错位。
      final stations = List<CainiaoStation>.of(_stations);
      var replaced = false;
      for (var si = 0; si < stations.length && !replaced; si++) {
        final station = stations[si];
        final parcels = List<CainiaoParcel>.of(station.parcels);
        for (var pi = 0; pi < parcels.length; pi++) {
          if (parcels[pi].normalizedWaybill != key) continue;
          parcels[pi] = parcels[pi].copyWith(pickupCode: code);
          replaced = true;
          break;
        }
        if (replaced) {
          stations[si] = CainiaoStation(
              name: station.name, address: station.address, parcels: parcels);
        }
      }
      setState(() {
        if (replaced) _stations = stations;
        _notice = replaced ? null : '包裹列表已变化，请刷新后再试';
        _noticeWarn = !replaced;
      });
    } on CainiaoException catch (e) {
      if (!mounted || !identical(_client, client)) return;
      setState(() {
        _notice = _messageOf(e);
        _noticeWarn = true;
      });
    } catch (_) {
      if (!mounted || !identical(_client, client)) return;
      setState(() {
        _notice = '网络连接失败，请稍后重试';
        _noticeWarn = true;
      });
    } finally {
      _resolving.remove(key);
      // 失败分支不一定会重建界面，这里补一次刷新让卡片上的转圈消失。
      if (mounted && identical(_client, client)) setState(() {});
    }
  }

  /// 标记已取件并在本地移除：本机记住运单号，之后刷新也不会再显示。
  Future<void> _markPicked(CainiaoParcel parcel) async {
    final key = parcel.normalizedWaybill;
    if (key.isEmpty) return;
    final removed = Set<String>.of(_removed)..add(key);
    await CainiaoStore.saveRemoved(removed);
    if (!mounted) return;
    setState(() => _removed = removed);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.tr('已标记取件并移除'))),
    );
  }

  Future<void> _restoreRemoved() async {
    final removed = <String>{};
    await CainiaoStore.saveRemoved(removed);
    if (!mounted) return;
    setState(() => _removed = removed);
  }

  void _openFullIdentity(CainiaoIdentity id) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _FullIdentityPage(
        identity: id,
        meta: _meta,
        barcode: _barcodeMode,
        onRefresh: () async {
          final client = _client;
          if (client == null) return null;
          try {
            final code = await client.fetchIdentityCode();
            if (!mounted || !identical(_client, client)) return null;
            final fresh = CainiaoIdentity(code: code, fetchedAt: DateTime.now());
            setState(() => _identity = fresh);
            return fresh;
          } catch (_) {
            return null;
          }
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return StyledPageScaffold(
      appBar: AppBar(
        centerTitle: true,
        titleSpacing: 16,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ServiceIcon(
              icon: Icons.local_shipping_rounded,
              color: Color(0xFF1E88E5),
              size: 24,
              logoAsset: _logoAsset,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                S.tr('菜鸟驿站'),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          if (_jar != null) ...[
            IconButton(
              tooltip: S.tr('刷新'),
              onPressed: _loading ? null : () => _loadPackages(),
              icon: _loading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              tooltip: S.tr('退出登录'),
              onPressed: _logout,
              icon: const Icon(Icons.logout_rounded),
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: _booting
            ? const LoadingState(rows: 3)
            : _jar == null
                ? _buildLoggedOut(context)
                : Column(
                    children: [
                      _buildTabs(context),
                      Expanded(
                        child: _tab == 0
                            ? _buildParcels(context)
                            : _buildIdentity(context),
                      ),
                    ],
                  ),
      ),
    );
  }

  // ----------------------------------------------------------- 未登录

  /// 未登录引导页（方案 B）：顶部渐变带 + 图标 + 主副标题 + 三枚功能标签，
  /// 底部固定主按钮与两行小字说明。
  Widget _buildLoggedOut(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final topInset = MediaQuery.of(context).padding.top;
    const titleInk = Color(0xFF0F172A);
    const subInk = Color(0xFF64748B);
    const footInk = Color(0xFF94A3B8);
    const brandInk = Color(0xFF185FA5);
    final wide = MediaQuery.of(context).size.width >= 600;

    return Stack(
      children: [
        // 背景：顶部渐变带 + 右上圆晕
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 210 + topInset,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFFD6E6FB),
                  const Color(0xFFEAF2FD).withValues(alpha: 0.55),
                  Colors.white.withValues(alpha: 0),
                ],
                stops: const [0.0, 0.6, 1.0],
              ),
            ),
          ),
        ),
        Positioned(
          top: topInset - 70,
          right: -70,
          child: IgnorePointer(
            child: Container(
              width: 220,
              height: 220,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFFBFD9F8).withValues(alpha: 0.55),
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          bottom: false,
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(24, 20 + topInset, 24, 8),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: wide ? 520 : 460),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const ServiceIcon(
                                icon: Icons.local_shipping_rounded,
                                color: Color(0xFF1E88E5),
                                size: 30,
                                logoAsset: _logoAsset,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      S.tr('纯本地 · 校园服务'),
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1.0,
                                        color: Color(0xFF1E88E5),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      S.tr('淘宝账号授权 · 仅读取本人包裹'),
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: subInk,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 26),
                          Text(
                            S.tr('取件码与身份码\n一页看清'),
                            style: const TextStyle(
                              fontSize: 30,
                              height: 1.22,
                              fontWeight: FontWeight.w800,
                              color: titleInk,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            S.tr('登录一次淘宝，待取包裹、入库照片与亮码全部就位。'),
                            style: const TextStyle(
                              fontSize: 13.5,
                              height: 1.55,
                              color: subInk,
                            ),
                          ),
                          const SizedBox(height: 20),
                          // 示例取件码卡
                          _PreviewCard(title: S.tr('取件码 · 示例'), code: '3-2-1001'),
                          const SizedBox(height: 18),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _CapChip(icon: Icons.inventory_2_rounded, label: S.tr('待取包裹')),
                              _CapChip(icon: Icons.qr_code_2_rounded, label: S.tr('身份码亮码')),
                              _CapChip(icon: Icons.copy_rounded, label: S.tr('一键复制')),
                            ],
                          ),
                          const SizedBox(height: 14),
                          // 保留旧版说明小字（含纯本地说明）
                          Text(
                            S.tr('登录后自动读取待取包裹与身份码，取件码可一键复制。\n纯本地功能：包裹与身份码只读取你本人名下的菜鸟驿站数据，不经过任何第三方服务器；淘宝登录态仅保存在本机。'),
                            style: const TextStyle(
                              fontSize: 12,
                              height: 1.6,
                              color: subInk,
                            ),
                          ),
                          if (_notice != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              S.tr(_notice!),
                              style: TextStyle(
                                fontSize: AppTheme.fontSmall,
                                height: 1.5,
                                color: _noticeWarn
                                    ? context.warningColor
                                    : context.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // 底部操作区
              Padding(
                padding: EdgeInsets.fromLTRB(24, 8, 24, 16 + bottomInset),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 520 : 460),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: FilledButton.icon(
                            onPressed: _openLogin,
                            icon: const Icon(Icons.login_rounded, size: 20),
                            label: Text(
                              S.tr('用淘宝账号登录'),
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: brandInk,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const _HairLine(),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: Text(
                                S.tr('无锡学院 · 校园专属服务'),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.2,
                                  color: brandInk,
                                ),
                              ),
                            ),
                            const _HairLine(),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          S.tr('纯本地运行 · 不经过第三方服务器'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12, color: footInk),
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
    );
  }

  // ----------------------------------------------------------- 导航条

  Widget _buildTabs(BuildContext context) {
    final waiting = _waitingCount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: _TabButton(
              label: S.tr('我的包裹') + (waiting > 0 ? ' ($waiting)' : ''),
              active: _tab == 0,
              onTap: () {
                _stopTicker();
                setState(() => _tab = 0);
              },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _TabButton(
              label: S.tr('身份码'),
              active: _tab == 1,
              onTap: () {
                setState(() => _tab = 1);
                if (_identity == null || _identity!.expired) {
                  unawaited(_loadIdentity());
                } else {
                  _startTicker();
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  int get _waitingCount {
    var n = 0;
    for (final s in _stations) {
      n += s.waiting
          .where((p) => !_removed.contains(p.normalizedWaybill))
          .length;
    }
    return n;
  }

  /// 入库照片是淘宝 CDN 图片，需要带登录 Cookie 才能加载。
  Map<String, String>? get _imageHeaders => _imageHeadersCache;

  Map<String, String>? _headersFor(Map<String, String>? jar) {
    if (jar == null || jar.isEmpty) return null;
    return {
      'Cookie': jar.entries.map((e) => '${e.key}=${e.value}').join('; '),
      'Referer': 'https://pages-fast.m.taobao.com/',
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 6.0; Nexus 5 Build/MRA58N) '
              'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36',
    };
  }

  // ----------------------------------------------------------- 包裹

  Widget _buildParcels(BuildContext context) {
    if (_loading && _stations.isEmpty) {
      return const LoadingState(rows: 4);
    }
    if (_needActivate) {
      return EmptyState(
        icon: Icons.storefront_rounded,
        message: S.tr('还需激活菜鸟驿站'),
        hint: S.tr('请先到手机淘宝「菜鸟驿站」里激活取件，再回来刷新。'),
        action: FilledButton(
          onPressed: () => _loadPackages(),
          child: Text(S.tr('我已激活，刷新')),
        ),
      );
    }
    if (_error != null && _stations.isEmpty) {
      return ErrorState(message: S.tr(_error!), onRetry: () => _loadPackages());
    }
    final waiting = <(int, int, CainiaoParcel)>[];
    final picked = <(int, int, CainiaoParcel)>[];
    final keyword = _query.trim().toUpperCase();
    for (var si = 0; si < _stations.length; si++) {
      final s = _stations[si];
      for (var pi = 0; pi < s.parcels.length; pi++) {
        final p = s.parcels[pi];
        if (_removed.contains(p.normalizedWaybill)) continue;
        if (keyword.isNotEmpty && !p.normalizedWaybill.contains(keyword)) {
          continue;
        }
        (p.picked ? picked : waiting).add((si, pi, p));
      }
    }
    final searching = keyword.isNotEmpty;
    return RefreshIndicator(
      onRefresh: () => _loadPackages(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          _buildSearchBar(context),
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                S.tr(_notice!),
                style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  color: _noticeWarn ? context.warningColor : context.textSecondary,
                ),
              ),
            ),
          if (waiting.isEmpty && picked.isEmpty)
            EmptyState(
              icon: Icons.inventory_2_outlined,
              message: S.tr(searching ? '没有找到该运单号' : '暂时没有待取包裹'),
              hint: S.tr(searching
                  ? '请核对运单号后重试。'
                  : '有新包裹到站时，下拉刷新即可看到。'),
              action: searching
                  ? OutlinedButton(
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                      child: Text(S.tr('清除搜索')),
                    )
                  : OutlinedButton(
                      onPressed: () => _loadPackages(),
                      child: Text(S.tr('刷新')),
                    ),
            ),
          if (waiting.isNotEmpty) ...[
            _SectionTitle(
              title: S.trArgs('待取包裹 {n}', {'n': waiting.length}),
            ),
            for (final item in waiting)
              _ParcelCard(
                parcel: item.$3,
                resolving: _resolving.contains(item.$3.normalizedWaybill),
                headers: _imageHeaders,
                onCopy: () => _copyCode(item.$3),
                onCopyWaybill: item.$3.waybillNo.trim().isEmpty
                    ? null
                    : () => _copyWaybill(item.$3),
                onResolve: item.$3.masked
                    ? () => _resolveCode(item.$3)
                    : null,
                onPicked: item.$3.normalizedWaybill.isEmpty
                    ? null
                    : () => _markPicked(item.$3),
              ),
          ],
          if (picked.isNotEmpty) ...[
            const SizedBox(height: 6),
            _SectionTitle(
              title: S.trArgs('已取 {n} 件', {'n': picked.length}),
            ),
            for (final item in picked)
              _PickedRow(
                parcel: item.$3,
                onRemove: item.$3.normalizedWaybill.isEmpty
                    ? null
                    : () => _markPicked(item.$3),
              ),
          ],
          if (_removed.isNotEmpty) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.center,
              child: TextButton(
                onPressed: _restoreRemoved,
                child: Text(S.trArgs('恢复已移除的 {n} 件', {'n': _removed.length})),
              ),
            ),
          ],
          const SizedBox(height: 18),
          Text(
            S.tr('淘宝登录态仅保存在本机'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: AppTheme.fontCaption, color: context.textTertiary),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: _searchController,
        onChanged: (v) => setState(() => _query = v),
        textInputAction: TextInputAction.search,
        style: TextStyle(fontSize: AppTheme.fontBody, color: context.textPrimary),
        decoration: InputDecoration(
          isDense: true,
          hintText: S.tr('按运单号搜索'),
          hintStyle: TextStyle(fontSize: AppTheme.fontBody, color: context.textTertiary),
          prefixIcon: Icon(Icons.search_rounded, size: 20, color: context.textTertiary),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  tooltip: S.tr('清除'),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _query = '');
                  },
                  icon: Icon(Icons.close_rounded, size: 18, color: context.textTertiary),
                ),
          filled: true,
          fillColor: context.cardColor,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          border: OutlineInputBorder(
            borderRadius: AppTheme.radiusMdAll,
            borderSide: BorderSide(color: context.borderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: AppTheme.radiusMdAll,
            borderSide: BorderSide(color: context.borderColor),
          ),
        ),
      ),
    );
  }

  // ----------------------------------------------------------- 身份码

  Widget _buildIdentity(BuildContext context) {
    final id = _identity;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        AppCard(
          radius: AppTheme.radiusLg,
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    S.tr('身份码'),
                    style: TextStyle(
                      fontSize: AppTheme.fontTitle,
                      fontWeight: FontWeight.w700,
                      color: context.textPrimary,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: context.actionColor.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      S.tr('菜鸟驿站'),
                      style: TextStyle(fontSize: AppTheme.fontCaption, color: context.actionColor),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _ModeSwitch(
                barcodeMode: _barcodeMode,
                onChanged: (v) => setState(() => _barcodeMode = v),
              ),
              const SizedBox(height: 14),
              if (_identityLoading && id == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else if (_identityError != null && id == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Column(
                    children: [
                      Text(
                        S.tr(_identityError!),
                        style: TextStyle(color: context.textSecondary, fontSize: AppTheme.fontBody),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: _loadIdentity,
                        child: Text(S.tr('重试')),
                      ),
                    ],
                  ),
                )
              else if (id != null) ...[
                GestureDetector(
                  onTap: () => _openFullIdentity(id),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: _IdentityCode(
                      code: id.code,
                      barcode: _barcodeMode,
                      width: 240,
                      qrSize: 200,
                      barcodeHeight: 96,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _CountdownBar(identity: id, loading: _identityLoading),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _identityLoading ? null : _loadIdentity,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(S.tr('立即换码')),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(borderRadius: AppTheme.radiusMdAll),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  S.tr(_barcodeMode ? '点条形码可全屏亮码' : '点二维码可全屏亮码'),
                  style: TextStyle(fontSize: AppTheme.fontCaption, color: context.textTertiary),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          S.tr('身份码和包裹数据只读取你本人名下，淘宝登录态仅保存在本机。'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: AppTheme.fontCaption, color: context.textTertiary),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- 子组件

/// 条码 / 二维码切换。
class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.barcodeMode, required this.onChanged});

  final bool barcodeMode;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget item(String label, bool active, VoidCallback onTap) {
      return Expanded(
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active ? context.actionColor : Colors.transparent,
              borderRadius: AppTheme.radiusMdAll,
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: AppTheme.fontSmall,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? Colors.white : context.textSecondary,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 34,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: AppTheme.radiusMdAll,
        border: Border.all(color: context.borderColor),
      ),
      child: Row(
        children: [
          item(S.tr('条形码'), barcodeMode, () => onChanged(true)),
          item(S.tr('二维码'), !barcodeMode, () => onChanged(false)),
        ],
      ),
    );
  }
}

/// 身份码展示：默认 Code 128 条形码，也可切回二维码。
class _IdentityCode extends StatelessWidget {
  const _IdentityCode({
    required this.code,
    required this.barcode,
    required this.width,
    required this.qrSize,
    required this.barcodeHeight,
  });

  final String code;
  final bool barcode;
  final double width;
  final double qrSize;
  final double barcodeHeight;

  @override
  Widget build(BuildContext context) {
    if (!barcode) {
      return QrImageView(
        data: code,
        version: QrVersions.auto,
        size: qrSize,
        backgroundColor: Colors.white,
        eyeStyle: const QrEyeStyle(
          eyeShape: QrEyeShape.square,
          color: Colors.black,
        ),
        dataModuleStyle: const QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.square,
          color: Colors.black,
        ),
      );
    }
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Code128View(
            data: code,
            height: barcodeHeight,
            color: Colors.black,
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                code,
                style: const TextStyle(
                  fontSize: 13,
                  letterSpacing: 1.5,
                  color: Colors.black87,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({required this.label, required this.active, required this.onTap});

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 42,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? context.actionColor : context.cardColor,
          borderRadius: AppTheme.radiusMdAll,
          border: active ? null : Border.all(color: context.borderColor),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: AppTheme.fontBody,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? Colors.white : context.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: AppTheme.fontBody,
              fontWeight: FontWeight.w700,
              color: context.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// 未登录页示例卡片：取件码 + 条形码示意。
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.title, required this.code});

  final String title;
  final String code;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1E5E9C).withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: const TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF3FF),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  S.tr('待取'),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1E88E5),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            code,
            style: const TextStyle(
              fontSize: 34,
              height: 1.1,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: Color(0xFF0F172A),
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: SizedBox(
                  height: 42,
                  child: CustomPaint(painter: _PreviewBarsPainter()),
                ),
              ),
              const SizedBox(width: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    S.tr('驿站亮码'),
                    style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'CODE 128',
                    style: TextStyle(
                      fontSize: 10.5,
                      letterSpacing: 0.8,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 仅作装饰的条码示意，不承载数据。
class _PreviewBarsPainter extends CustomPainter {
  static const List<int> _widths = [3, 1, 2, 1, 1, 3, 2, 1, 1, 2, 3, 1, 2, 2, 1, 3, 1, 1, 2, 2, 1];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF0F172A);
    var x = 0.0;
    final unit = size.width / 44;
    var bar = true;
    for (final w in _widths) {
      final width = w * unit * 0.62;
      if (bar) {
        canvas.drawRect(Rect.fromLTWH(x, 0, width, size.height), paint);
      }
      x += width * 1.35;
      bar = !bar;
      if (x >= size.width) break;
    }
  }

  @override
  bool shouldRepaint(covariant _PreviewBarsPainter oldDelegate) => false;
}

/// 能力标签。
class _CapChip extends StatelessWidget {
  const _CapChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF3FF),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: const Color(0xFF1E88E5)),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1E88E5),
            ),
          ),
        ],
      ),
    );
  }
}

/// 细装饰线。
class _HairLine extends StatelessWidget {
  const _HairLine();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 1,
      color: const Color(0xFF185FA5).withValues(alpha: 0.35),
    );
  }
}

class _ParcelCard extends StatelessWidget {
  const _ParcelCard({
    required this.parcel,
    required this.resolving,
    required this.onCopy,
    required this.onCopyWaybill,
    this.onResolve,
    this.onPicked,
    this.headers,
  });

  /// 固定卡片高度：信息压缩成三行，避免有/无照片时列表跳动。
  static const double cardHeight = 112;
  static const double _thumbSize = 64;

  final CainiaoParcel parcel;
  final bool resolving;
  final VoidCallback onCopy;
  final VoidCallback? onCopyWaybill;
  final VoidCallback? onResolve;
  final VoidCallback? onPicked;
  final Map<String, String>? headers;

  @override
  Widget build(BuildContext context) {
    final hasCode = parcel.hasPickupCode;
    final carrier = cainiaoCarrierName(parcel.carrier);
    final imageUrl = (parcel.imageUrl ?? '').trim();
    final arrived = parcel.arrivedLabel.isEmpty
        ? ''
        : S.trArgs('{t} 到站', {'t': parcel.arrivedLabel});
    return AppCard(
      radius: AppTheme.radiusMd,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: SizedBox(
        height: cardHeight - 20,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const ServiceIcon(
                  icon: Icons.local_shipping_rounded,
                  color: Color(0xFF1E88E5),
                  size: 16,
                  logoAsset: 'assets/images/cainiao_logo.png',
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    parcel.stationName.isEmpty ? S.tr('菜鸟驿站') : parcel.stationName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppTheme.fontSmall,
                      fontWeight: FontWeight.w600,
                      color: context.textPrimary,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: context.actionColor.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    S.tr('待取'),
                    style: TextStyle(fontSize: AppTheme.fontCaption, color: context.actionColor),
                  ),
                ),
                if (onPicked != null)
                  SizedBox(
                    width: 28,
                    height: 28,
                    child: IconButton(
                      tooltip: S.tr('标记已取件'),
                      padding: EdgeInsets.zero,
                      iconSize: 18,
                      onPressed: onPicked,
                      icon: Icon(Icons.check_circle_outline_rounded,
                          color: context.actionColor),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (hasCode)
                          GestureDetector(
                            onTap: onCopy,
                            behavior: HitTestBehavior.opaque,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Text(
                                    parcel.pickupCode,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 22,
                                      height: 1.15,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.0,
                                      color: context.textPrimary,
                                    ),
                                  ),
                                ),
                                Icon(Icons.copy_rounded,
                                    size: 14, color: context.textTertiary),
                              ],
                            ),
                          )
                        else
                          InkWell(
                            onTap: onResolve,
                            borderRadius: AppTheme.radiusMdAll,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                children: [
                                  Icon(Icons.lock_clock_outlined,
                                      size: 15, color: context.textTertiary),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      S.tr('码已隐藏，点按补全'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: AppTheme.fontSmall,
                                        fontWeight: FontWeight.w600,
                                        color: context.actionColor,
                                      ),
                                    ),
                                  ),
                                  if (resolving)
                                    SizedBox(
                                      width: 13,
                                      height: 13,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: context.textTertiary,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            if (carrier.isNotEmpty)
                              Flexible(
                                child: Text(
                                  carrier,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: AppTheme.fontCaption,
                                    color: context.textSecondary,
                                  ),
                                ),
                              ),
                            if (carrier.isNotEmpty &&
                                (arrived.isNotEmpty || parcel.tailLabel.isNotEmpty))
                              const SizedBox(width: 6),
                            if (arrived.isNotEmpty)
                              Text(
                                arrived,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: AppTheme.fontCaption,
                                  color: context.textTertiary,
                                ),
                              )
                            else if (parcel.tailLabel.isNotEmpty)
                              Text(
                                S.trArgs('尾号 {t}', {'t': parcel.tailLabel}),
                                style: TextStyle(
                                  fontSize: AppTheme.fontCaption,
                                  color: context.textTertiary,
                                ),
                              ),
                          ],
                        ),
                        if (parcel.waybillNo.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: InkWell(
                              onTap: onCopyWaybill,
                              borderRadius: AppTheme.radiusMdAll,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      parcel.waybillNo,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: context.textTertiary,
                                      ),
                                    ),
                                  ),
                                  if (onCopyWaybill != null) ...[
                                    const SizedBox(width: 3),
                                    Icon(Icons.copy_rounded,
                                        size: 11, color: context.textTertiary),
                                  ],
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (imageUrl.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    _ParcelThumb(url: imageUrl, size: _thumbSize, headers: headers),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 入库照片缩略图：加载中占位，失败时显示占位图标而不撑破固定布局。
class _ParcelThumb extends StatelessWidget {
  const _ParcelThumb({required this.url, required this.size, this.headers});

  final String url;
  final double size;

  /// 仓库照片 CDN 需要带淘宝登录态与 Referer 才能取到，缺了会回 403。
  final Map<String, String>? headers;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: size,
        height: size,
        child: Image.network(
          url,
          fit: BoxFit.cover,
          headers: headers,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return Container(
              color: context.borderColor.withValues(alpha: .35),
              alignment: Alignment.center,
              child: const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          },
          errorBuilder: (context, error, stackTrace) => Container(
            color: context.borderColor.withValues(alpha: .35),
            alignment: Alignment.center,
            child: Icon(Icons.image_not_supported_outlined,
                size: 22, color: context.textTertiary),
          ),
        ),
      ),
    );
  }
}

class _PickedRow extends StatelessWidget {
  const _PickedRow({required this.parcel, this.onRemove});

  final CainiaoParcel parcel;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Row(
        children: [
          Icon(Icons.check_circle_outline_rounded, size: 16, color: context.textTertiary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              parcel.waybillNo.isEmpty ? S.tr('包裹') : parcel.waybillNo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: AppTheme.fontSmall, color: context.textTertiary),
            ),
          ),
          if (parcel.arrivedLabel.isNotEmpty)
            Text(
              parcel.arrivedLabel,
              style: TextStyle(fontSize: AppTheme.fontCaption, color: context.textTertiary),
            ),
          if (onRemove != null)
            SizedBox(
              width: 32,
              height: 32,
              child: IconButton(
                tooltip: S.tr('移除'),
                padding: EdgeInsets.zero,
                iconSize: 18,
                onPressed: onRemove,
                icon: Icon(Icons.close_rounded, color: context.textTertiary),
              ),
            ),
        ],
      ),
    );
  }
}

class _CountdownBar extends StatelessWidget {
  const _CountdownBar({required this.identity, required this.loading});

  final CainiaoIdentity identity;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final left = identity.remaining;
    final total = CainiaoIdentity.ttl.inMilliseconds;
    final ms = left.inMilliseconds;
    final fraction = total <= 0 ? 0.0 : (ms / total).clamp(0.0, 1.0);
    final m = left.inMinutes;
    final s = left.inSeconds % 60;
    final text = loading
        ? S.tr('正在换码…')
        : S.trArgs('{m}:{s} 后自动刷新', {
            'm': m,
            's': s.toString().padLeft(2, '0'),
          });
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 4,
            backgroundColor: context.borderColor,
            color: fraction < .25 ? context.warningColor : context.actionColor,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          text,
          style: TextStyle(fontSize: AppTheme.fontCaption, color: context.textSecondary),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- 全屏亮码

/// 全屏亮码页：白底大码（默认条形码，可切二维码），进入时保持屏幕常亮。
class _FullIdentityPage extends StatefulWidget {
  const _FullIdentityPage({
    required this.identity,
    required this.meta,
    required this.barcode,
    this.onRefresh,
  });

  final CainiaoIdentity identity;
  final Map<String, String> meta;
  final bool barcode;

  /// 过期后向菜鸟请求新码；返回 null 表示这次没换成。
  final Future<CainiaoIdentity?> Function()? onRefresh;

  @override
  State<_FullIdentityPage> createState() => _FullIdentityPageState();
}

class _FullIdentityPageState extends State<_FullIdentityPage> {
  static const _channel = MethodChannel('wxxy/cainiao_screen');

  late CainiaoIdentity _id;
  Timer? _ticker;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _id = widget.identity;
    _setKeepOn(true);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_id.expired) {
        if (!_refreshing) _refresh();
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _setKeepOn(false);
    super.dispose();
  }

  Future<void> _refresh() async {
    final refresh = widget.onRefresh;
    if (refresh == null) return;
    _refreshing = true;
    try {
      final fresh = await refresh();
      if (!mounted || fresh == null) return;
      setState(() => _id = fresh);
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _setKeepOn(bool on) async {
    try {
      await _channel.invokeMethod('keepOn', on);
    } catch (_) {
      // 旧版本系统没有这条通道时忽略，页面仍可正常使用。
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = _id;
    final left = id.remaining;
    final m = left.inMinutes;
    final s = left.inSeconds % 60;
    final tail = widget.meta['mobileTail'] ?? '';
    final nick = widget.meta['nick'] ?? '';
    final who = [
      if (nick.isNotEmpty) nick,
      if (tail.isNotEmpty) '尾号 $tail',
    ].join(' · ');
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
        centerTitle: true,
        title: Text(S.tr('身份码')),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  color: Colors.white,
                  child: _IdentityCode(
                    code: id.code,
                    barcode: widget.barcode,
                    width: 300,
                    qrSize: 260,
                    barcodeHeight: 130,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  S.trArgs('{m}:{s} 后自动刷新', {
                    'm': m,
                    's': s.toString().padLeft(2, '0'),
                  }),
                  style: const TextStyle(fontSize: 13, color: Colors.black54),
                ),
                if (who.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    who,
                    style: const TextStyle(fontSize: 13, color: Colors.black45),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- 登录弹窗

class _LoginOutcome {
  const _LoginOutcome({
    required this.stage,
    this.riskUrl,
    this.phone = '',
  });

  final CainiaoLoginStage stage;
  final String? riskUrl;
  final String phone;
}

class _LoginDialog extends StatefulWidget {
  const _LoginDialog({required this.login});

  final CainiaoLoginClient login;

  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  String? _error;
  bool _busy = false;
  bool _sending = false;
  int _cooldown = 0;
  Timer? _cooldownTimer;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _cooldown = 60;
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() {
        _cooldown--;
        if (_cooldown <= 0) t.cancel();
      });
    });
  }

  Future<void> _send() async {
    final phone = _phone.text.trim();
    if (!RegExp(r'^1\d{10}$').hasMatch(phone)) {
      setState(() => _error = '请输入 11 位手机号');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final err = await widget.login.sendSms(phone);
      if (!mounted) return;
      if (err != null) {
        setState(() => _error = err);
      } else {
        _startCooldown();
        setState(() => _error = null);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = '网络连接失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _submit() async {
    final phone = _phone.text.trim();
    final code = _code.text.trim();
    if (!RegExp(r'^1\d{10}$').hasMatch(phone)) {
      setState(() => _error = '请输入 11 位手机号');
      return;
    }
    if (code.isEmpty) {
      setState(() => _error = '请输入验证码');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final err = await widget.login.verifySms(phone, code);
      if (!mounted) return;
      if (err != null) {
        setState(() {
          _busy = false;
          _error = err;
        });
        return;
      }
      var result =
          await widget.login.continueAfterVerify(widget.login.lastLoginBody);
      if (!mounted) return;
      if (result.stage == CainiaoLoginStage.needSelect &&
          result.accounts.isNotEmpty) {
        final acc = result.accounts.first;
        result = await widget.login
            .selectAccount(widget.login.selectReturnUrl, acc.uniqId);
      }
      if (!mounted) return;
      if (result.stage == CainiaoLoginStage.riskCheck) {
        Navigator.of(context).pop(_LoginOutcome(
          stage: result.stage,
          riskUrl: result.riskUrl ?? widget.login.lastRiskUrl,
          phone: phone,
        ));
        return;
      }
      if (result.stage == CainiaoLoginStage.done) {
        Navigator.of(context).pop(_LoginOutcome(
          stage: CainiaoLoginStage.done,
          phone: phone,
        ));
        return;
      }
      setState(() {
        _busy = false;
        _error = result.message.isEmpty ? '登录没有成功，请重试' : result.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '网络连接失败，请稍后重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: context.cardColor,
      shape: RoundedRectangleBorder(borderRadius: AppTheme.radiusLgAll),
      title: Text(S.tr('登录淘宝')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              S.tr('用手机号接收验证码登录，仅用于读取你名下的菜鸟驿站包裹与身份码。'),
              style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  color: context.textSecondary,
                  height: 1.5),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  height: 46,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: context.textPrimary.withValues(alpha: .05),
                    borderRadius: AppTheme.radiusMdAll,
                  ),
                  child: Text('+86', style: TextStyle(color: context.textSecondary)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    maxLength: 11,
                    decoration: EntryDialog.field(context, S.tr('手机号'),
                            icon: Icons.phone_iphone_rounded)
                        .copyWith(counterText: ''),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    decoration: EntryDialog.field(context, S.tr('4 位验证码'),
                            icon: Icons.pin_outlined)
                        .copyWith(counterText: ''),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 46,
                  child: OutlinedButton(
                    onPressed: _busy || _sending || _cooldown > 0 ? null : _send,
                    style: OutlinedButton.styleFrom(
                      shape:
                          RoundedRectangleBorder(borderRadius: AppTheme.radiusMdAll),
                    ),
                    child: Text(
                      _cooldown > 0
                          ? '${_cooldown}s'
                          : (_sending ? S.tr('发送中') : S.tr('获取验证码')),
                    ),
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                S.tr(_error!),
                style: TextStyle(
                    fontSize: AppTheme.fontSmall, color: context.dangerColor),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(S.tr('取消')),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(borderRadius: AppTheme.radiusMdAll),
          ),
          child: Text(_busy ? S.tr('登录中…') : S.tr('登录')),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- 风控 WebView

/// 风控验证页：用户自己在 WebView 里完成验证，完成后把 cookie 并回登录会话。
class _RiskWebViewPage extends StatefulWidget {
  const _RiskWebViewPage({required this.url, required this.login});

  final String url;
  final CainiaoLoginClient login;

  @override
  State<_RiskWebViewPage> createState() => _RiskWebViewPageState();
}

class _RiskWebViewPageState extends State<_RiskWebViewPage> {
  static const _cookieUrls = [
    'https://www.taobao.com',
    'https://login.m.taobao.com',
    'https://h5api.m.taobao.com',
    'https://pages-fast.m.taobao.com',
    'https://www.cainiao.com',
  ];

  WebViewController? _ctl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final ctl = WebViewController();
    await ctl.setJavaScriptMode(JavaScriptMode.unrestricted);
    await ctl.setBackgroundColor(Colors.white);
    await ctl.setNavigationDelegate(NavigationDelegate(
      onPageFinished: (_) {
        _tryCollect();
      },
    ));
    if (!mounted) return;
    setState(() => _ctl = ctl);
    await ctl.loadRequest(Uri.parse(widget.url));
  }

  Future<void> _tryCollect() async {
    if (_saving) return;
    final ctl = _ctl;
    if (ctl == null) return;
    try {
      final raw = await ctl.runJavaScriptReturningResult('document.cookie');
      final cookie = raw.toString().replaceAll(RegExp(r'^"|"$'), '');
      if (cookie.isNotEmpty) {
        widget.login.mergeCookies(cookie);
      }
      if (!_saving) {
        _saving = true;
        // 走原生 CookieManager 才能拿到 HttpOnly 的 cookie2；拿不到就退回 document.cookie。
        for (final url in _cookieUrls) {
          try {
            final header = await const MethodChannel('wxxy/cainiao_cookie')
                .invokeMethod<String>('cookie', {'url': url});
            if (header != null && header.isNotEmpty) {
              widget.login.mergeCookies(header);
            }
          } catch (_) {}
        }
        if (!mounted) return;
        if (widget.login.hasSession) {
          Navigator.of(context).pop(true);
        } else {
          _saving = false;
        }
      }
    } catch (_) {
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctl = _ctl;
    return StyledPageScaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text(S.tr('完成安全验证')),
        actions: [
          TextButton(
            onPressed: _saving ? null : _tryCollect,
            child: Text(S.tr('我已完成验证')),
          ),
        ],
      ),
      body: ctl == null
          ? const LoadingState(rows: 3)
          : WebViewWidget(controller: ctl),
    );
  }
}
