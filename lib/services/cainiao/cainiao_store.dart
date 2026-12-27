import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../storage_service.dart';

/// 发起异步操作时固定学校账号和本次菜鸟登录，不能在请求结束时重新取值。
typedef CainiaoEpoch = ({int account, int session});
typedef CainiaoCache = ({DateTime at, List<Map<String, dynamic>> rows});
typedef CainiaoSnapshot = ({
  Map<String, String> cookies,
  Map<String, String> meta,
  CainiaoCache? packages,
  Set<String> removed,
});

/// 仅保留当前账号的一份加密记录。退出、换号和迟到的写入都经过同一队列。
class CainiaoStore {
  CainiaoStore._();

  static const _secure = FlutterSecureStorage();
  static const _key = 'cainiao_session_v2';
  static const _legacy = [
    'cainiao_cookies',
    'cainiao_meta',
    'cainiao_packages',
    'cainiao_removed'
  ];
  static const packagesTtl = Duration(minutes: 10);
  static const _web = MethodChannel('wxxy/cainiao_cookie');
  static final revision = ValueNotifier<int>(0);
  static CainiaoEpoch get epoch => (
        account: StorageService.accountRevision.value,
        session: revision.value,
      );

  static Future<void>? _tail;
  static Future<T> _serial<T>(Future<T> Function() action) async {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    try {
      if (previous != null) await previous;
      return await action();
    } finally {
      if (identical(_tail, done.future)) _tail = null;
      done.complete();
    }
  }

  static Future<void> _dropLegacy() async {
    // 旧版没有可核实的归属，不能把历史会话自动交给升级后的首位使用者。
    for (final key in _legacy) {
      try {
        await _secure.delete(key: key);
      } catch (_) {}
    }
  }

  static Future<String> _owner() async =>
      StorageService.accountKey(await SharedPreferences.getInstance()) ??
      'guest';

  static Future<Map<String, dynamic>> _record(String owner) async {
    final raw = await _secure.read(key: _key);
    if (raw == null) return {};
    try {
      final data = jsonDecode(raw);
      if (data is Map<String, dynamic> && data['owner'] == owner) return data;
    } on FormatException {
      // 无法解析的缓存不展示。
    }
    return {};
  }

  static Future<Map<String, dynamic>> _load() async {
    final start = epoch;
    try {
      return await _serial(() async {
        final data = await _record(await _owner());
        return start == epoch ? data : <String, dynamic>{};
      });
    } catch (_) {
      return {};
    }
  }

  static Future<bool> _update(Map<String, dynamic> values, CainiaoEpoch start,
      {bool replace = false}) async {
    try {
      return await _serial(() async {
        if (start != epoch) return false;
        final owner = await _owner();
        final data = replace ? <String, dynamic>{} : await _record(owner);
        if (start != epoch ||
            (data.isEmpty && !values.containsKey('cookies'))) {
          return false;
        }
        data['owner'] = owner;
        data.addAll(values);
        await _secure.write(key: _key, value: jsonEncode(data));
        return start == epoch;
      });
    } catch (_) {
      return false;
    }
  }

  static Map<String, String> _strings(Object? value) => value is Map
      ? {
          for (final e in value.entries)
            if (e.key is String && e.value is String && e.value.isNotEmpty)
              e.key as String: e.value as String
        }
      : {};

  static Future<CainiaoSnapshot?> restore() async {
    final start = epoch;
    await _serial(_dropLegacy);
    final data = await _load();
    final jar = _strings(data['cookies']);
    if (jar.isEmpty || start != epoch) return null;
    return (
      cookies: jar,
      meta: _strings(data['meta']),
      packages: _cache(data),
      removed: _removed(data)
    );
  }

  static Future<Map<String, String>?> loadCookies() async =>
      (await restore())?.cookies;
  static Future<bool> hasSession() async => (await loadCookies()) != null;
  static Future<Map<String, String>> loadMeta() async =>
      _strings((await _load())['meta']);

  static Future<bool> signIn(Map<String, String> cookies,
      Map<String, String> meta, CainiaoEpoch start) {
    if (start != epoch || cookies.isEmpty) return Future.value(false);
    revision.value++;
    return _update({'cookies': Map.of(cookies), 'meta': Map.of(meta)}, epoch,
        replace: true);
  }

  static Future<bool> saveCookies(Map<String, String> jar,
          {CainiaoEpoch? expected}) =>
      _update({'cookies': Map.of(jar)}, expected ?? epoch);

  static Future<bool> savePackages(List<Map<String, dynamic>> rows,
          {CainiaoEpoch? expected, DateTime? at}) =>
      _update(
          {'rows': rows, 'at': (at ?? DateTime.now()).millisecondsSinceEpoch},
          expected ?? epoch);

  static CainiaoCache? _cache(Map<String, dynamic> data) {
    final at = data['at'];
    final rows = data['rows'];
    if (at is! int || rows is! List || at <= 0 || at > 8640000000000000) {
      return null;
    }
    return (
      at: DateTime.fromMillisecondsSinceEpoch(at),
      rows: rows.whereType<Map<String, dynamic>>().toList(growable: false)
    );
  }

  static Future<List<Map<String, dynamic>>?> loadPackages(
      {bool allowStale = false}) async {
    final cache = _cache(await _load());
    if (cache == null) return null;
    final age = DateTime.now().difference(cache.at);
    if (!allowStale && (age.isNegative || age > packagesTtl)) return null;
    return cache.rows;
  }

  static Future<Set<String>> loadRemoved() async => _removed(await _load());

  static Set<String> _removed(Map<String, dynamic> data) {
    final raw = data['removed'];
    if (raw is! List) return {};
    return raw
        .whereType<String>()
        .map((s) => s.trim().toUpperCase())
        .where((s) => s.isNotEmpty)
        .toSet();
  }

  static Future<bool> saveRemoved(Set<String> values,
          {CainiaoEpoch? expected}) =>
      _update({'removed': values.toList()}, expected ?? epoch);

  /// 只清本服务使用的网页 Cookie，不影响校园网、一卡通等 WebView。
  static Future<bool> clearWebSession() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      await _web
          .invokeMethod<void>('clear')
          .timeout(const Duration(seconds: 3));
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> clear() async {
    // 必须在第一个 await 前使全部在途请求过期。
    revision.value++;
    final clearing = _serial(() async {
      try {
        await _secure.delete(key: _key);
      } catch (_) {
        try {
          await _secure.write(key: _key, value: '{}');
        } catch (_) {}
      }
      await _dropLegacy();
    });
    // 原生 WebView 可能尚未初始化，不让它阻塞安全存储的读取或下次登录。
    await Future.wait<void>([clearing, clearWebSession().then<void>((_) {})]);
  }
}
