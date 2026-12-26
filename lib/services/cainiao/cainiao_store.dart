import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 菜鸟（淘宝）会话的本机存储。
///
/// ## 存什么
///
/// * `cookie` —— 淘宝登录后的整份 cookie 罐（`cookie2` / `unb` / `_m_h5_tk` …）。
///   它就是凭据本身，等价于账号密码，只能进 `flutter_secure_storage`。
/// * `meta` —— 昵称、手机号尾号这些展示用信息（JSON），不涉密但同处一份文件。
/// * `packages` —— 最近一次包裹列表缓存（JSON），断网时也能看上次的结果。
///
/// ## 为什么缓存写在普通 SharedPreferences 里
///
/// 包裹列表包含取件码与手机尾号，比 cookie 略轻，但也不该明文落盘在
/// 可被其他 App 读的位置。统一放 secure storage，量很小（几百字节），
/// 换来的是「清数据只清一处」：见 [clear]。
class CainiaoStore {
  CainiaoStore._();

  static const FlutterSecureStorage _secure = FlutterSecureStorage();

  static const String _kCookies = 'cainiao_cookies';
  static const String _kMeta = 'cainiao_meta';
  static const String _kPackages = 'cainiao_packages';
  static const String _kRemoved = 'cainiao_removed';

  static const Duration packagesTtl = Duration(minutes: 10);

  static Map<String, String>? _cookieCache;

  // ---------------------------------------------------------------- 会话

  /// 读取 cookie 罐；没有就返回 null（未登录）。
  static Future<Map<String, String>?> loadCookies() async {
    if (_cookieCache != null) return Map.of(_cookieCache!);
    try {
      final raw = await _secure.read(key: _kCookies);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final jar = <String, String>{};
      decoded.forEach((k, v) {
        final key = k.toString().trim();
        final val = v?.toString() ?? '';
        if (key.isNotEmpty && val.isNotEmpty) jar[key] = val;
      });
      if (jar.isEmpty) return null;
      _cookieCache = jar;
      return Map.of(jar);
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveCookies(Map<String, String> jar) async {
    _cookieCache = Map.of(jar);
    try {
      await _secure.write(key: _kCookies, value: jsonEncode(jar));
    } catch (_) {
      // 写失败不阻断本次使用：内存里还有。
    }
  }

  /// 当前登录账号的展示信息：`{"nick":"…","mobileTail":"7576"}`。
  static Future<Map<String, String>> loadMeta() async {
    try {
      final raw = await _secure.read(key: _kMeta);
      if (raw == null || raw.isEmpty) return const {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      return decoded.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''));
    } catch (_) {
      return const {};
    }
  }

  static Future<void> saveMeta(Map<String, String> meta) async {
    try {
      await _secure.write(key: _kMeta, value: jsonEncode(meta));
    } catch (_) {}
  }

  static Future<bool> hasSession() async =>
      (await loadCookies()) != null;

  // ---------------------------------------------------------------- 包裹缓存

  static Future<void> savePackages(List<Map<String, dynamic>> rows) async {
    try {
      await _secure.write(
        key: _kPackages,
        value: jsonEncode({
          'at': DateTime.now().millisecondsSinceEpoch,
          'rows': rows,
        }),
      );
    } catch (_) {}
  }

  /// 读缓存包裹；过期返回 null（调用方应重新拉取）。
  static Future<List<Map<String, dynamic>>?> loadPackages({
    bool allowStale = false,
  }) async {
    try {
      final raw = await _secure.read(key: _kPackages);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final at = (decoded['at'] as num?)?.toInt();
      if (!allowStale && at != null) {
        final age = DateTime.now().millisecondsSinceEpoch - at;
        if (age > packagesTtl.inMilliseconds) return null;
      }
      final rows = decoded['rows'];
      if (rows is! List) return null;
      return rows
          .whereType<Map>()
          .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
          .toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------- 本地已取

  /// 读本机标记为「已取件并移除」的运单号集合（归一化：去空格转大写）。
  static Future<Set<String>> loadRemoved() async {
    try {
      final raw = await _secure.read(key: _kRemoved);
      if (raw == null || raw.isEmpty) return <String>{};
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <String>{};
      return decoded
          .map((e) => e.toString().trim().toUpperCase())
          .where((e) => e.isNotEmpty)
          .toSet();
    } catch (_) {
      return <String>{};
    }
  }

  static Future<void> saveRemoved(Set<String> values) async {
    try {
      final cleaned = values
          .map((e) => e.trim().toUpperCase())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
      await _secure.write(key: _kRemoved, value: jsonEncode(cleaned));
    } catch (_) {}
  }

  /// 退出登录 / 清数据：会话、meta、缓存全清。
  static Future<void> clear() async {
    _cookieCache = null;
    for (final key in [_kCookies, _kMeta, _kPackages, _kRemoved]) {
      try {
        await _secure.delete(key: key);
      } catch (_) {}
    }
  }
}
