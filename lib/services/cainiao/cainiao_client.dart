import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'cainiao_models.dart';
import 'cainiao_signer.dart';
import 'cainiao_store.dart';

/// 菜鸟接口的错误类型。界面按类型给不同引导，不用解析错误字符串。
enum CainiaoErrorKind {
  /// 连不上 / 超时。
  network,

  /// 淘宝登录态失效，需要重新登录。
  sessionExpired,

  /// 操作过于频繁（淘宝限流）。
  rateLimited,

  /// 手淘里还没激活菜鸟驿站取件。
  needActivate,

  /// 淘宝网关拒绝直调（需要走 WebView 降级）。
  gatewayBlocked,

  /// 返回内容看不懂 / 其它业务失败。
  parse,
}

class CainiaoException implements Exception {
  const CainiaoException(this.kind, this.message);

  final CainiaoErrorKind kind;
  final String message;

  bool get needsLogin => kind == CainiaoErrorKind.sessionExpired;

  @override
  String toString() => 'CainiaoException($kind): $message';
}

/// 菜鸟驿站（淘宝）客户端。
///
/// 只做三件事：把 cookie 罐带上、按规矩签名、把返回翻译成模型。
/// 会话生命周期与缓存策略在页面层，这里不持全局状态。
class CainiaoClient {
  CainiaoClient(this.jar, {Random? random, http.Client? httpClient})
      : _random = random ?? Random(),
        _httpClient = httpClient;

  /// 当前 cookie 罐（可变，调用后自动存回 [CainiaoStore]）。
  final Map<String, String> jar;
  final Random _random;
  final http.Client? _httpClient;

  static const String _gateway = 'https://h5api.m.taobao.com/h5/';
  static const String _referer = 'https://pages-fast.m.taobao.com/';

  static const String apiIdentityMessage =
      'mtop.cainiao.pickup.identity.getIdentityMessage';
  static const String apiQueryMultiStationPackages =
      'mtop.cainiao.pickup.search.queryMultiStationPackages';
  static const String apiMultiOneSearch =
      'mtop.cainiao.pickup.search.multiOneSearch';
  static const String apiAliveProbe =
      'mtop.cainiao.pickup.search.getTimeStamp';

  static const int pageSize = 10;

  /// 从本机存储恢复会话；没有就返回 null。
  static Future<CainiaoClient?> fromStore() async {
    final jar = await CainiaoStore.loadCookies();
    if (jar == null || jar.isEmpty) return null;
    return CainiaoClient(jar);
  }

  // ------------------------------------------------------------- 对外接口

  /// 探活：用于恢复缓存会话后判断它是否还有效。
  Future<void> probe() async {
    await _call(apiAliveProbe, '1.0', const {});
  }

  /// 身份码（亮码用）。返回空串视为无效。
  Future<String> fetchIdentityCode() async {
    final body = await _call(apiIdentityMessage, '1.0', const {});
    // 响应结构：data.data.{identityCode, accountName, phone}（data 是外层业务壳）。
    final code = _firstNonEmpty([
      _str(_nested(body, ['data', 'data', 'identityCode'])),
      _str(_nested(body, ['data', 'identityCode'])),
    ]);
    if (code.isEmpty) {
      throw const CainiaoException(
          CainiaoErrorKind.parse, '没拿到身份码，请在淘宝里确认已开通取件码');
    }
    return code;
  }

  /// 拉取驿站与包裹。
  ///
  /// [pages] 控制最多翻几页（每页 10 件）。默认 2 页足够覆盖一般学生的
  /// 待取量，页面上「刷新」也只需一次往返。
  Future<List<CainiaoStation>> fetchStations({int pages = 2}) async {
    final byKey = <String, _StationAccum>{};
    for (var page = 1; page <= pages; page++) {
      final body = await _call(apiQueryMultiStationPackages, '1.0', {
        'stationType': 'XY',
        'pageNo': page,
        'pageSize': pageSize,
      });
      final list = _stationList(body);
      if (list is! List || list.isEmpty) break;
      for (final raw in list) {
        final item = _asMap(raw);
        if (item == null) continue;
        final stationMsg =
            _asMap(item['stationMessageDTO']) ?? const <String, dynamic>{};
        final station = _asMap(item['station']) ?? const <String, dynamic>{};
        final name = _firstNonEmpty([
          _str(stationMsg['stationName']),
          _str(stationMsg['name']),
          _str(station['stationName']),
          '菜鸟驿站',
        ]);
        final address = _firstNonEmpty([
          _str(stationMsg['stationAddress']),
          _str(stationMsg['address']),
        ]);
        final stationId = _firstNonEmpty([
          _str(stationMsg['stationId']),
          _str(station['stationId']),
          _str(station['id']),
        ]);
        final key = '$stationId|$name';
        final acc = byKey.putIfAbsent(
            key, () => _StationAccum(name, address, stationId));

        final groups = item['groupList'];
        final parcels = <Map<String, dynamic>>[];
        if (groups is List) {
          for (final g in groups) {
            final gm = _asMap(g);
            if (gm == null) continue;
            final wb = gm['certainPickupWaybillList'] ??
                gm['waybillList'] ??
                gm['list'];
            const keys = [
              'packageList',
              'packages',
              'pkgList',
              'waybillList',
              'cabinetPackages',
              'packageDTOList',
              'mailNoList',
              'list',
            ];
            if (wb is List) {
              parcels.addAll(wb.map(_asMap).whereType<Map<String, dynamic>>());
            } else {
              for (final k in keys) {
                final v = gm[k];
                if (v is List) {
                  parcels
                      .addAll(v.map(_asMap).whereType<Map<String, dynamic>>());
                }
              }
            }
          }
        }
        // 兜底：某些版本直接把包裹挂在 item 上。
        for (final k in const [
          'certainPickupWaybillList',
          'packageList',
          'packages',
          'pkgList',
        ]) {
          final v = item[k];
          if (v is List) {
            parcels.addAll(v.map(_asMap).whereType<Map<String, dynamic>>());
          }
        }
        for (final p in parcels) {
          final parcel = _parseParcel(p, stationId: stationId, stationName: name);
          if (parcel != null) acc.add(parcel);
        }
      }
    }

    final out = byKey.values.map((a) => a.build()).toList(growable: false);
    DateTime? latestOf(CainiaoStation s) {
      DateTime? latest;
      for (final p in s.parcels) {
        final t = p.arrivedAt ?? p.signTime;
        if (t != null && (latest == null || t.isAfter(latest))) latest = t;
      }
      return latest;
    }

    out.sort((a, b) {
      // 有待取的排前面，其次按最近到站时间（新的在前），无时间的垫底。
      final aw = a.waiting.isNotEmpty, bw = b.waiting.isNotEmpty;
      if (aw != bw) return aw ? -1 : 1;
      final at = latestOf(a), bt = latestOf(b);
      if (at != null && bt != null && at != bt) return bt.compareTo(at);
      if (at != null && bt == null) return -1;
      if (at == null && bt != null) return 1;
      return 0;
    });
    return out;
  }

  /// 列表里的取件码可能被脱敏（`***`），用运单号再查一次。
  ///
  /// 上游 `multiOneSearch` 也可能仍返回脱敏码，这时回到列表里找
  /// （最多 3 页）。查不到返回 null，页面维持脱敏展示。
  Future<String?> resolvePickupCode(String waybillNo) async {
    // ① 列表直出完整取件码：优先、不额外消耗查询次数。
    final fromList = await _pickupCodeFromList(waybillNo);
    if (fromList != null) return fromList;
    // ② 按运单号查：确认仍在站待取（status=="3"）才回列表补码。
    //    multiOneSearch 的 pickupCode 已脱敏成 ***，不可直接使用。
    final now = DateTime.now().millisecondsSinceEpoch;
    final trace = '$now-${_hex(12)}';
    final searchKey = 'ST_${now}_POINT_0_${_random.nextInt(1000)}';
    final Map<String, dynamic> body;
    try {
      body = await _call(apiMultiOneSearch, '1.0', {
        'searchValue': waybillNo,
        'stationType': 'XN',
        'source': 'DEFAULT',
        'traceId': trace,
        'stationCode': 'POINT_0',
        'searchKey': searchKey,
      });
    } on CainiaoException catch (e) {
      // 查无此单（如 waybill-5047）才是「没有可取件码」；登录失效、限流、
      // 未激活、网关拦截要往上抛，页面才能给出对应引导。
      if (e.kind == CainiaoErrorKind.parse) return null;
      rethrow;
    }
    final resps = _nested(body, ['data', 'data', 'pkgResultResps']) ??
        _nested(body, ['data', 'pkgResultResps']);
    var waiting = false;
    if (resps is List) {
      for (final r in resps) {
        final rm = _asMap(r);
        final list = rm?['certainPickupWaybillList'];
        if (list is! List) continue;
        for (final raw in list) {
          final m = _asMap(raw);
          if (m == null || _str(m['waybillNo']) != waybillNo) continue;
          if (_str(m['status']) == '3') waiting = true;
        }
      }
    }
    if (!waiting) return null;
    return _pickupCodeFromList(waybillNo);
  }

  /// 翻列表找完整取件码；脱敏（含 `*`）视为无码。
  Future<String?> _pickupCodeFromList(String waybillNo) async {
    for (var page = 1; page <= 3; page++) {
      final body = await _call(apiQueryMultiStationPackages, '1.0', {
        'stationType': 'XY',
        'pageNo': page,
        'pageSize': pageSize,
      });
      final list = _stationList(body);
      if (list is! List || list.isEmpty) break;
      final found = _findCodeInList(list, waybillNo);
      if (found != null) return found;
    }
    return null;
  }

  /// 列表接口的真实路径是 data.data.stationPackageAssembleList；
  /// 兼容个别版本只包一层 data。
  static dynamic _stationList(Map<String, dynamic> body) {
    final inner = _nested(body, ['data', 'data', 'stationPackageAssembleList']);
    if (inner is List) return inner;
    return _nested(body, ['data', 'stationPackageAssembleList']);
  }

  String? _findCodeInList(List<dynamic> list, String waybillNo) {
    for (final raw in list) {
      final item = _asMap(raw);
      if (item == null) continue;
      final groups = item['groupList'];
      final parcels = <Map<String, dynamic>>[];
      if (groups is List) {
        for (final g in groups) {
          final gm = _asMap(g);
          if (gm == null) continue;
          for (final k in const [
            'certainPickupWaybillList',
            'waybillList',
            'list',
            'packageList',
            'packages',
            'pkgList',
          ]) {
            final v = gm[k];
            if (v is List) {
              parcels.addAll(v.map(_asMap).whereType<Map<String, dynamic>>());
            }
          }
        }
      }
      for (final p in parcels) {
        if (_str(p['waybillNo']) != waybillNo) continue;
        final code = _str(p['pickupCode']);
        if (code.isNotEmpty && !code.contains('*')) return code;
      }
    }
    return null;
  }

  // ------------------------------------------------------------- mtop 调用

  Future<Map<String, dynamic>> _call(
    String api,
    String version,
    Map<String, dynamic> data, {
    bool retryToken = true,
  }) async {
    final t = DateTime.now().millisecondsSinceEpoch;
    final dataText = jsonEncode(data);
    final token = CainiaoSigner.tokenOf(jar['_m_h5_tk']);
    final sign = CainiaoSigner.sign(token: token, t: t, data: dataText);
    final uri = Uri.parse('$_gateway${api.toLowerCase()}/${version.toLowerCase()}/'
        '?jsv=2.6.1'
        '&appKey=${CainiaoSigner.appKey}'
        '&t=$t'
        '&sign=$sign'
        '&api=${Uri.encodeQueryComponent(api)}'
        '&v=${Uri.encodeQueryComponent(version)}'
        '&needLogin=true'
        '&type=originaljson'
        '&dataType=json'
        '&data=${Uri.encodeQueryComponent(dataText)}');

    final external = _httpClient != null;
    final client = _httpClient ?? http.Client();
    final http.Response resp;
    try {
      final req = http.Request('GET', uri)..followRedirects = false;
      req.headers['Cookie'] = _cookieHeader();
      req.headers['Referer'] = _referer;
      req.headers['User-Agent'] = _ua;
      final streamed =
          await client.send(req).timeout(const Duration(seconds: 15));
      resp = await http.Response.fromStream(streamed);
      if (!external) client.close();
    } catch (_) {
      if (!external) client.close();
      throw const CainiaoException(
          CainiaoErrorKind.network, '网络不太好，稍后再试');
    }

    _absorbCookies(resp.headers['set-cookie']);

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw CainiaoException(
          CainiaoErrorKind.network, '淘宝服务暂时不可用（${resp.statusCode}）');
    }

    Map<String, dynamic> body;
    try {
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      body = _asMap(decoded) ?? <String, dynamic>{};
    } catch (_) {
      throw const CainiaoException(
          CainiaoErrorKind.parse, '淘宝返回内容看不懂，请稍后重试');
    }

    final ret = body['ret'];
    final ret0 = ret is List && ret.isNotEmpty ? _str(ret.first) : '';
    if (ret0.startsWith('SUCCESS')) {
      // data 有时是 JSON 字符串，统一展开成对象。
      final rawData = body['data'];
      if (rawData is String && rawData.trim().isNotEmpty) {
        try {
          final inner = _asMap(jsonDecode(rawData));
          if (inner != null) body['data'] = inner;
        } catch (_) {}
      }
      return body;
    }

    final upper = ret0.toUpperCase();
    final retryable = upper.contains('TOKEN_EMPTY') ||
        upper.contains('TOKEN_EXPIRED') ||
        upper.contains('TOKEN_EXOIRED');
    if (retryable) {
      final newToken = jar['_m_h5_tk'];
      if (retryToken && newToken != null && newToken.isNotEmpty) {
        return _call(api, version, data, retryToken: false);
      }
      throw const CainiaoException(
          CainiaoErrorKind.sessionExpired, '淘宝登录已过期，请重新登录');
    }
    if (upper.contains('SESSION_EXPIRED')) {
      throw const CainiaoException(
          CainiaoErrorKind.sessionExpired, '淘宝登录已过期，请重新登录');
    }
    if (upper.contains('LIMIT')) {
      throw const CainiaoException(
          CainiaoErrorKind.rateLimited, '操作过于频繁，稍后再试');
    }
    if (ret0.contains('waybill-5026') || ret0.contains('手淘用户不存在')) {
      throw const CainiaoException(CainiaoErrorKind.needActivate,
          '先在手机淘宝打开一次菜鸟驿站，激活取件功能后再试');
    }
    if (upper.contains('FAIL_SYS_ILLEGAL_ACCESS')) {
      throw const CainiaoException(
          CainiaoErrorKind.gatewayBlocked, '淘宝要求完成一次安全验证');
    }
    throw CainiaoException(
        CainiaoErrorKind.parse, '淘宝返回异常（${ret0.isEmpty ? '未知' : ret0}）');
  }

  String _cookieHeader() =>
      jar.entries.map((e) => '${e.key}=${e.value}').join('; ');

  static const String _ua =
      'Mozilla/5.0 (Linux; Android 6.0; Nexus 5 Build/MRA58N) '
      'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36';

  /// 把 `Set-Cookie` 里的键值吸收进罐子；值为 `deleted`/空则删掉。
  void _absorbCookies(String? header) {
    if (header == null || header.isEmpty) return;
    // http 包会把多条 Set-Cookie 用 ", " 拼成一条；按「逗号 + 新 cookie 名=」
    // 再拆开（Expires 里的逗号后面是空格 + 数字，不会误拆）。
    final parts = header.split(RegExp(r',\s*(?=[A-Za-z0-9_\-]+=)'));
    var changed = false;
    for (final part in parts) {
      final head = part.split(';').first.trim();
      final eq = head.indexOf('=');
      if (eq <= 0) continue;
      final k = head.substring(0, eq).trim();
      final v = head.substring(eq + 1).trim();
      if (k.isEmpty) continue;
      if (v.isEmpty || v == 'deleted') {
        if (jar.remove(k) != null) changed = true;
      } else if (jar[k] != v) {
        jar[k] = v;
        changed = true;
      }
    }
    if (changed) {
      unawaited(CainiaoStore.saveCookies(jar));
    }
  }

  // ------------------------------------------------------------- 解析

  CainiaoParcel? _parseParcel(
    Map<String, dynamic> raw, {
    required String stationId,
    required String stationName,
  }) {
    final waybill = _str(raw['waybillNo']);
    if (waybill.isEmpty) return null;
    final status = _str(raw['status']);
    final pickedWaybill = _str(raw['pickedWaybill']);
    final signRaw = raw['signTime'];
    final signTime = _parseTime(signRaw);
    // status 为空时不要按「非 3」直接判成已取；signTime 为 0/空也不代表已签收。
    final picked = (status.isNotEmpty && status != '3') ||
        signTime != null ||
        pickedWaybill == 'true';
    return CainiaoParcel(
      waybillNo: waybill,
      stationName: stationName,
      stationId: _firstNonEmpty([_str(raw['stationId']), stationId]),
      pickupCode: _str(raw['pickupCode']),
      carrier: _carrierName(_firstNonEmpty([
        _str(raw['upCpCode']),
        _str(raw['cpCode']),
        _str(raw['companyCode']),
      ])),
      receiverTail: _str(raw['privacyNumber']),
      status: status,
      picked: picked,
      arrivedAt: _parseTime(raw['collectionTime']),
      signTime: signTime,
      imageUrl: _firstNonEmpty([
        _str(raw['inStorePicUrl']),
        _str(raw['inStorePic']),
        _str(raw['inStoreImgUrl']),
        _str(raw['storePicUrl']),
        _str(raw['parcelPicUrl']),
        _str(raw['packagePicUrl']),
        _str(raw['goodsPicUrl']),
        _str(raw['imageUrl']),
        _str(raw['picUrl']),
        _str(raw['pic']),
      ]),
    );
  }

  static DateTime? _parseTime(dynamic value) {
    if (value == null) return null;
    if (value is num) {
      final n = value.toInt();
      if (n <= 0) return null;
      return DateTime.fromMillisecondsSinceEpoch(n < 100000000000 ? n * 1000 : n);
    }
    final s = value.toString().trim();
    if (s.isEmpty) return null;
    final asInt = int.tryParse(s);
    if (asInt != null) return _parseTime(asInt);
    return DateTime.tryParse(s.replaceFirst(' ', 'T'));
  }

  static String _carrierName(String code) => cainiaoCarrierName(code);

  String _hex(int length) {
    const chars = '0123456789abcdef';
    return List.generate(
        length, (_) => chars[_random.nextInt(chars.length)]).join();
  }

  // ------------------------------------------------------------- 小工具

  static Map<String, dynamic>? _asMap(dynamic v) {
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return v.map((k, val) => MapEntry(k.toString(), val));
    return null;
  }

  static String _str(dynamic v) => v == null ? '' : v.toString().trim();


  static String _firstNonEmpty(List<String> values) {
    for (final v in values) {
      if (v.trim().isNotEmpty) return v.trim();
    }
    return '';
  }

  /// 取 `body['data']['data']['x']` 这类嵌套；任一层缺失返回 null。
  static dynamic _nested(Map<String, dynamic> body, List<String> path) {
    dynamic cur = body;
    for (final key in path) {
      if (cur is Map) {
        cur = cur[key];
      } else {
        return null;
      }
    }
    return cur;
  }
}

class _StationAccum {
  _StationAccum(this.name, this.address, this.stationId);

  final String name;
  final String address;
  final String stationId;
  final Map<String, CainiaoParcel> _byWaybill = {};

  void add(CainiaoParcel p) {
    // 同运单重复出现时保留有取件码的那条。
    final old = _byWaybill[p.waybillNo];
    if (old == null || (!old.hasPickupCode && p.hasPickupCode)) {
      _byWaybill[p.waybillNo] = p;
    }
  }

  CainiaoStation build() {
    final list = _byWaybill.values.toList()
      ..sort((a, b) {
        if (a.picked != b.picked) return a.picked ? 1 : -1;
        final at = a.arrivedAt, bt = b.arrivedAt;
        if (at == null && bt == null) return 0;
        if (at == null) return 1;
        if (bt == null) return -1;
        return bt.compareTo(at);
      });
    return CainiaoStation(name: name, address: address, parcels: list);
  }
}
