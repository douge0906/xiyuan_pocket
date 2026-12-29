import 'dart:async';
import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../services/app_locale.dart';
import '../../services/cainiao/cainiao_client.dart';
import '../../services/cainiao/cainiao_login.dart';
import '../../services/cainiao/cainiao_models.dart';
import '../../services/cainiao/cainiao_store.dart';
import '../../services/cainiao/cainiao_photo.dart';
import '../../services/storage_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_card.dart';
import '../../widgets/deer_art.dart';
import '../../widgets/entry_dialog.dart';
import '../../widgets/code128_view.dart';
import '../../widgets/service_icon.dart';
import '../../widgets/state_views.dart';
import '../../widgets/style_chrome.dart';

part 'cainiao/identity.dart';
part 'cainiao/landing.dart';
part 'cainiao/login.dart';
part 'cainiao/parcels.dart';

/// 菜鸟驿站（淘宝）取件页。
///
/// 只服务一个场景：学校里的淘宝菜鸟驿站。登录一次淘宝，之后能看自己名下
/// 的待取包裹与取件码，以及在门口亮身份码（默认条形码，可切二维码）。
class CainiaoPage extends StatefulWidget {
  const CainiaoPage({super.key});

  @override
  State<CainiaoPage> createState() => _CainiaoPageState();
}

class _CainiaoPageState extends State<CainiaoPage> with WidgetsBindingObserver {
  static const String _logoAsset = 'assets/images/cainiao_logo.png';

  CainiaoClient? _client;
  Map<String, String> _meta = const {};
  List<CainiaoStation> _stations = const [];

  /// 本机已标记「已取件并移除」的运单号（归一化大写），这些包裹不再展示。
  Set<String> _removed = <String>{};
  Set<String> _savedRemoved = <String>{};
  bool _booting = true;
  bool _loading = false;
  bool _openingLogin = false;
  DateTime? _fetchedAt;
  bool _cached = false;
  String? _error;
  String? _notice;

  /// 提示条是否以告警色显示（仅补码/网络等异常为 true，过程提示保持普通色）。
  bool _noticeWarn = false;
  bool _needActivate = false;
  int _tab = 0;

  /// 包裹搜索关键词；为空时展示全部包裹。
  String _query = '';
  final TextEditingController _searchController = TextEditingController();

  /// 身份码展示形态：默认条形码（Code 128），可切二维码。
  bool _barcodeMode = true;

  final _resolving = <String>{};
  late final _codes = _PickupIdController(
    fetch: () => _client!.fetchIdentityCode(),
    expire: _expireSession,
    messageOf: _messageOf,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    StorageService.accountRevision.addListener(_resetSession);
    CainiaoStore.revision.addListener(_resetSession);
    _boot();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _codes.setForeground(state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    StorageService.accountRevision.removeListener(_resetSession);
    CainiaoStore.revision.removeListener(_resetSession);
    _codes.dispose();
    _searchController.dispose();
    super.dispose();
  }

  bool _active(CainiaoEpoch start) => mounted && start == CainiaoStore.epoch;

  Future<void> _boot() async {
    final start = CainiaoStore.epoch;
    final session = await CainiaoStore.restore();
    if (!_active(start)) return;
    if (session == null) {
      setState(() => _booting = false);
      return;
    }
    final cache = session.packages;
    setState(() {
      _client = CainiaoClient(session.cookies);
      _meta = session.meta;
      _savedRemoved = _removed = session.removed;
      _stations = _stationsFromCache(cache?.rows);
      _fetchedAt = cache?.at;
      _cached = cache != null;
      _booting = false;
    });
    await _loadPackages();
  }

  List<CainiaoStation> _stationsFromCache(List<Map<String, dynamic>>? rows) {
    if (rows == null || rows.isEmpty) return const [];
    final byKey = <String, List<CainiaoParcel>>{};
    final names = <String, String>{};
    final addrs = <String, String>{};
    for (final row in rows) {
      final CainiaoParcel p;
      try {
        p = CainiaoParcel.fromJson(row);
      } catch (_) {
        continue;
      }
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

  List<Map<String, dynamic>> _rows(List<CainiaoStation> stations) => [
        for (final s in stations)
          for (final p in s.parcels)
            {...p.toJson(), 'stationAddress': s.address},
      ];

  Future<void> _loadPackages() async {
    final client = _client;
    if (client == null || _loading) return;
    final start = CainiaoStore.epoch;
    setState(() {
      _loading = true;
      _error = null;
      _notice = null;
      _noticeWarn = false;
      _needActivate = false;
    });
    try {
      final stations = await client.fetchStations();
      if (!_active(start)) return;
      final at = DateTime.now();
      setState(() {
        _stations = stations;
        _fetchedAt = at;
        _cached = false;
      });
      final saved = await CainiaoStore.savePackages(_rows(stations),
          expected: start, at: at);
      if (_active(start) && !saved) {
        setState(() => _error = '本次包裹未能保存到本机');
      }
    } on CainiaoException catch (e) {
      if (!_active(start)) return;
      if (e.needsLogin) {
        await _expireSession();
        return;
      }
      setState(() {
        _cached = _fetchedAt != null;
        _needActivate = e.kind == CainiaoErrorKind.needActivate;
        _error = _messageOf(e);
      });
    } catch (_) {
      if (!_active(start)) return;
      setState(() {
        _cached = _fetchedAt != null;
        _error = '网络连接失败，请稍后重试';
      });
    } finally {
      if (_active(start)) setState(() => _loading = false);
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

  Future<void> _expireSession() async {
    final clearing = CainiaoStore.clear();
    if (mounted) {
      setState(() {
        _notice = '淘宝登录已失效，请重新登录';
        _noticeWarn = true;
      });
    }
    await clearing;
  }

  Future<void> _logout() async {
    final start = CainiaoStore.epoch;
    final ok =
        await _confirm('确定退出登录？', '退出后将清除本机保存的淘宝登录态，需要重新登录才能查看包裹与身份码。', '退出登录');
    if (ok && _active(start)) await CainiaoStore.clear();
  }

  void _resetSession() {
    _codes.reset();
    _resolving.clear();
    _searchController.clear();
    setState(() {
      _client = null;
      _meta = const {};
      _stations = const [];
      _savedRemoved = _removed = <String>{};
      _booting = false;
      _loading = false;
      _cached = false;
      _fetchedAt = null;
      _error = null;
      _notice = null;
      _noticeWarn = false;
      _needActivate = false;
      _tab = 0;
      _query = '';
    });
  }

  Future<void> _openLogin() async {
    if (_openingLogin || _client != null) return;
    _openingLogin = true;
    final start = CainiaoStore.epoch;
    final login = CainiaoLoginClient();
    try {
      final result = await _requestLogin(login, start);
      if (result == null || !_active(start)) return;
      if (!login.hasSession) {
        _loginError('登录还没有完成，可以再试一次');
        return;
      }
      final meta = <String, String>{
        if (result.mobileTail.isNotEmpty) 'mobileTail': result.mobileTail,
        if (result.nick.isNotEmpty) 'nick': result.nick,
      };
      final cookies = Map<String, String>.of(login.cookies);
      final saving = CainiaoStore.signIn(cookies, meta, start);
      final signedIn = CainiaoStore.epoch;
      final saved = await saving;
      if (!_active(signedIn)) return;
      if (!saved) {
        _loginError('保存登录态失败，请重试');
        return;
      }
      setState(() {
        _client = CainiaoClient(cookies);
        _meta = meta;
      });
      await _loadPackages();
    } finally {
      login.dispose();
      _openingLogin = false;
    }
  }

  Future<void> _copyCode(CainiaoParcel parcel) async {
    if (!parcel.hasPickupCode) return;
    final start = CainiaoStore.epoch;
    await Clipboard.setData(ClipboardData(text: parcel.pickupCode));
    if (!mounted || start != CainiaoStore.epoch) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.tr('已复制取件码'))),
    );
  }

  Future<void> _copyWaybill(CainiaoParcel parcel) async {
    final waybill = parcel.waybillNo.trim();
    if (waybill.isEmpty) return;
    final start = CainiaoStore.epoch;
    await Clipboard.setData(ClipboardData(text: waybill));
    if (!mounted || start != CainiaoStore.epoch) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.tr('已复制运单号'))),
    );
  }

  Future<void> _resolveCode(CainiaoParcel parcel) async {
    final client = _client;
    if (client == null) return;
    final key = parcel.normalizedWaybill;
    final start = CainiaoStore.epoch;
    final snapshotTime = _fetchedAt;
    if (key.isEmpty || !_resolving.add(key)) return;
    setState(() {
      _notice = '正在补全取件码…';
      _noticeWarn = false;
    });
    try {
      final code = await client.resolvePickupCode(parcel.waybillNo);
      if (!_active(start)) return;
      if (_fetchedAt != snapshotTime) {
        setState(() {
          _notice = '包裹列表已变化，请刷新后再试';
          _noticeWarn = true;
        });
        return;
      }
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
      if (replaced && snapshotTime != null) {
        await CainiaoStore.savePackages(_rows(stations),
            expected: start, at: snapshotTime);
      }
    } on CainiaoException catch (e) {
      if (!_active(start)) return;
      if (e.needsLogin) {
        await _expireSession();
        return;
      }
      setState(() {
        _notice = _messageOf(e);
        _noticeWarn = true;
      });
    } catch (_) {
      if (!_active(start)) return;
      setState(() {
        _notice = '网络连接失败，请稍后重试';
        _noticeWarn = true;
      });
    } finally {
      if (_active(start)) setState(() => _resolving.remove(key));
    }
  }

  Future<void> _markPicked(CainiaoParcel parcel) async {
    final key = parcel.normalizedWaybill;
    if (key.isEmpty || _removed.contains(key)) return;
    await _setRemoved({..._removed, key}, undoKey: key);
  }

  Future<void> _restoreRemoved() => _setRemoved(<String>{});

  Future<void> _setRemoved(Set<String> removed, {String? undoKey}) async {
    final start = CainiaoStore.epoch;
    setState(() => _removed = removed);
    final saved = await CainiaoStore.saveRemoved(removed, expected: start);
    if (!mounted || start != CainiaoStore.epoch) return;
    // 存储按调用顺序写入。快速连续点击时，失败只能回退到最后一次写成功的状态。
    if (saved) _savedRemoved = removed;
    if (!identical(_removed, removed)) return;
    final messenger = ScaffoldMessenger.of(context)..removeCurrentSnackBar();
    if (!saved) {
      setState(() => _removed = _savedRemoved);
      messenger.showSnackBar(SnackBar(content: Text(S.tr('本次修改未能保存到本机'))));
      return;
    }
    if (undoKey == null) return;
    messenger.showSnackBar(SnackBar(
      content: Text(S.tr('已从本机列表移除')),
      action: SnackBarAction(
          label: S.tr('撤销'),
          onPressed: () {
            if (_active(start) && _removed.contains(undoKey)) {
              _setRemoved({..._removed}..remove(undoKey));
            }
          }),
    ));
  }

  void _openFullIdentity() {
    if (_codes.identity == null) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _FullIdentityPage(
        codes: _codes,
        meta: _meta,
        barcode: _barcodeMode,
      ),
    ));
  }

  void _setQuery(String value) => setState(() => _query = value);

  void _setBarcodeMode(bool value) => setState(() => _barcodeMode = value);

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return StyledPageScaffold(
      appBar: AppBar(
        backgroundColor: t.isAiry ? t.canvas : null,
        foregroundColor: t.isAiry ? t.ink : null,
        scrolledUnderElevation: t.isAiry ? 0 : null,
        centerTitle: true,
        titleSpacing: t.isAiry ? 6 : 16,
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
                style: t.isAiry
                    ? const TextStyle(
                        fontSize: AppTheme.fontHeading,
                        fontWeight: FontWeight.bold)
                    : null,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          if (_client != null) ...[
            if (_tab == 0)
              _RefreshAction(loading: _loading, refresh: _loadPackages)
            else
              ListenableBuilder(
                listenable: _codes,
                builder: (context, _) => _RefreshAction(
                    loading: _codes.loading, refresh: _codes.refresh),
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
            : _client == null
                ? _CainiaoWelcome(notice: _notice, onLogin: _openLogin)
                : Column(
                    children: [
                      _buildTabs(context),
                      Expanded(
                        child: _tab == 0
                            ? _buildParcels(context)
                            : _IdentityPanel(
                                codes: _codes,
                                barcode: _barcodeMode,
                                onModeChanged: _setBarcodeMode,
                                onOpen: _openFullIdentity,
                              ),
                      ),
                    ],
                  ),
      ),
    );
  }

  // ----------------------------------------------------------- 导航条

  Widget _buildTabs(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.tokens.isAiry
            ? context.tokens.well
            : context.actionColor.withValues(alpha: .075),
        borderRadius: AppTheme.radiusLgAll,
      ),
      child: Row(
        children: [
          Expanded(
              child: _TabButton(
            label: S.tr('我的包裹'),
            icon: Icons.inventory_2_outlined,
            active: _tab == 0,
            onTap: () => _selectTab(0),
          )),
          Expanded(
              child: _TabButton(
            label: S.tr('身份码'),
            icon: Icons.qr_code_scanner_rounded,
            active: _tab == 1,
            onTap: () => _selectTab(1),
          )),
        ],
      ),
    );
  }

  void _selectTab(int value) {
    if (_tab == value) return;
    FocusScope.of(context).unfocus();
    setState(() => _tab = value);
    _codes.setVisible(value == 1);
  }
}

class _RefreshAction extends StatelessWidget {
  const _RefreshAction({required this.loading, required this.refresh});
  final bool loading;
  final VoidCallback refresh;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: S.tr('刷新'),
      onPressed: loading ? null : refresh,
      icon: loading
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.refresh_rounded),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = active ? context.actionColor : context.textSecondary;
    return Semantics(
      button: true,
      selected: active,
      child: Material(
        color: active ? context.cardColor : Colors.transparent,
        borderRadius: AppTheme.radiusMdAll,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppTheme.radiusMdAll,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child:
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 19, color: ink),
                const SizedBox(width: 7),
                Flexible(
                    child: Text(label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: AppTheme.fontBody,
                            fontWeight:
                                active ? FontWeight.w700 : FontWeight.w500,
                            color: ink))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
