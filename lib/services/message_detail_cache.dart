import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/message.dart';

/// 详情缓存 —— **所有源共用的一套**。
///
/// 2026-12：正文缓存从 `SharedPreferences` 迁到应用缓存目录独立文件
/// （`<cacheDir>/message_details/<base64url>.json`）+ 64 条内存 LRU，
/// 避免 120+ 篇正文把 `FlutterSharedPreferences.xml` 撑到 300KB+ 拖慢全 App 写盘。
/// - 旧 SP 键在读取时透明兼容并异步迁移清理；
/// - 无原生 `path_provider` 的纯单测环境自动回落到 SharedPreferences 通道。
class MessageDetailCache {
  static const String _prefix = 'message_detail_';
  static const String _dirName = 'message_details';
  static const int _maxMem = 64;

  static final Map<String, MessageDetail> _mem = {};
  static Directory? _resolvedDir;
  static bool _dirProbed = false;

  /// 仅供测试注入临时目录，覆盖 `path_provider`。
  @visibleForTesting
  static Directory? debugCacheDir;

  @visibleForTesting
  static void debugReset() {
    _mem.clear();
    _resolvedDir = null;
    _dirProbed = false;
    debugCacheDir = null;
  }

  static String _key(String sourceId, String id) => '$_prefix$sourceId:$id';
  static String _memKey(String sourceId, String id) => '$sourceId:$id';

  static String _fileName(String sourceId, String id) =>
      '${base64Url.encode(utf8.encode('$sourceId:$id')).replaceAll('=', '')}.json';

  static Future<Directory?> _cacheDir() async {
    final override = debugCacheDir;
    if (override != null) {
      if (!await override.exists()) await override.create(recursive: true);
      return override;
    }
    if (_dirProbed) return _resolvedDir;
    _dirProbed = true;
    try {
      final root = await getApplicationCacheDirectory();
      final dir = Directory('${root.path}${Platform.pathSeparator}$_dirName');
      if (!await dir.exists()) await dir.create(recursive: true);
      _resolvedDir = dir;
      return dir;
    } catch (_) {
      _resolvedDir = null;
      return null;
    }
  }

  static void _putMem(String mk, MessageDetail detail) {
    _mem.remove(mk);
    _mem[mk] = detail;
    while (_mem.length > _maxMem) {
      _mem.remove(_mem.keys.first);
    }
  }

  /// 快速检查详情缓存是否已存在（供 SeedData 判空，不解码 JSON）。
  static Future<bool> exists(String sourceId, String id) async {
    if (sourceId.isEmpty || id.isEmpty) return false;
    final dir = await _cacheDir();
    if (dir != null) {
      if (_mem.containsKey(_memKey(sourceId, id))) return true;
      final file = File('${dir.path}${Platform.pathSeparator}${_fileName(sourceId, id)}');
      if (await file.exists()) return true;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(sourceId, id));
      return raw != null && raw.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<MessageDetail?> load(String sourceId, String id) async {
    try {
      final mk = _memKey(sourceId, id);
      final dir = await _cacheDir();
      if (dir != null) {
        final hit = _mem.remove(mk);
        if (hit != null) {
          _mem[mk] = hit;
          return hit;
        }
        final file =
            File('${dir.path}${Platform.pathSeparator}${_fileName(sourceId, id)}');
        if (await file.exists()) {
          final raw = await file.readAsString();
          if (raw.isNotEmpty) {
            final parsed = _fromJson(jsonDecode(raw) as Map<String, dynamic>);
            _putMem(mk, parsed);
            return parsed;
          }
        }
        // 兼容老版本落在 SharedPreferences 的正文：读出后异步迁到文件并移除旧 SP 键。
        final prefs = await SharedPreferences.getInstance();
        final legacyKey = _key(sourceId, id);
        final legacyRaw = prefs.getString(legacyKey);
        if (legacyRaw == null || legacyRaw.isEmpty) return null;
        final parsed = _fromJson(jsonDecode(legacyRaw) as Map<String, dynamic>);
        _putMem(mk, parsed);
        unawaited(() async {
          try {
            await file.writeAsString(legacyRaw, flush: false);
            await prefs.remove(legacyKey);
          } catch (_) {}
        }());
        return parsed;
      }

      // 回落路径（无 path_provider 的纯单测环境）
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(sourceId, id));
      if (raw == null || raw.isEmpty) return null;
      return _fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      // 缓存损坏当没有：宁可重新抓一次。
      return null;
    }
  }

  static Future<void> save(MessageDetail detail) async {
    try {
      final encoded = jsonEncode(_toJson(detail));
      final dir = await _cacheDir();
      if (dir != null) {
        if (!await dir.exists()) await dir.create(recursive: true);
        final file = File(
            '${dir.path}${Platform.pathSeparator}${_fileName(detail.sourceId, detail.id)}');
        await file.writeAsString(encoded, flush: false);
        _putMem(_memKey(detail.sourceId, detail.id), detail);
        // 若老版本 SP 里还有同键正文，顺手清掉释放 XML 体积。
        try {
          final prefs = await SharedPreferences.getInstance();
          final legacyKey = _key(detail.sourceId, detail.id);
          if (prefs.containsKey(legacyKey)) {
            await prefs.remove(legacyKey);
          }
        } catch (_) {}
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(detail.sourceId, detail.id), encoded);
    } catch (_) {
      // 存储失败不影响本次使用
    }
  }

  /// 清空内存与独立文件正文缓存（清缓存 / 退出清理时调用）。
  static Future<void> clearAll() async {
    _mem.clear();
    try {
      final dir = await _cacheDir();
      if (dir != null && await dir.exists()) {
        await dir.delete(recursive: true);
      }
      if (debugCacheDir == null) {
        _resolvedDir = null;
        _dirProbed = false;
      }
    } catch (_) {}
  }

  static Map<String, dynamic> _toJson(MessageDetail d) => {
        'id': d.id,
        'source_id': d.sourceId,
        'title': d.title,
        'date': d.date,
        'author': d.author,
        'url': d.url,
        'content': d.content,
        'attachments': d.attachments,
      };

  static MessageDetail _fromJson(Map<String, dynamic> j) => MessageDetail(
        id: (j['id'] ?? '').toString(),
        sourceId: (j['source_id'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        date: (j['date'] ?? '').toString(),
        author: (j['author'] ?? '').toString(),
        url: (j['url'] ?? '').toString(),
        content: (j['content'] ?? '').toString(),
        attachments: ((j['attachments'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(),
      );

  /// 供种子数据直接写入（键格式保持一致）。
  static Future<void> seed(Map<String, dynamic> raw) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final id = (raw['id'] ?? '').toString();
      final sourceId = (raw['source_id'] ?? '').toString();
      if (id.isEmpty || sourceId.isEmpty) return;
      final k = _key(sourceId, id);
      if (prefs.getString(k)?.isNotEmpty == true) return;
      await prefs.setString(k, jsonEncode(raw));
    } catch (_) {}
  }
}
