import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/academic_term.dart';
import 'storage_service.dart';

/// 数据、学期和时间组成同一份快照。旧设备级教材没有归属，不能猜给当前账号。
class TextbookStorage {
  static String _key(SharedPreferences p, String? year, String? term) {
    final now = currentAcademicTerm();
    return StorageService.scopedKey(
        p, 'books_v2_${year ?? now.xnm}_${term ?? now.xqm}');
  }

  static Future<void> saveBooks(List<Map<String, dynamic>> books,
      {String? semester, String? year, String? term, int? revision}) async {
    if (books.isEmpty) return;
    final p = await SharedPreferences.getInstance();
    if (revision != null && revision != StorageService.accountRevision.value) {
      return;
    }
    await p.setString(
        _key(p, year, term),
        jsonEncode({
          'books': books,
          'semester': semester,
          'at': DateTime.now().toIso8601String()
        }));
  }

  static Future<Map> _read(String? year, String? term) async {
    final p = await SharedPreferences.getInstance();
    try {
      final value = jsonDecode(p.getString(_key(p, year, term)) ?? '{}');
      if (value is Map) return value;
    } on FormatException {
      return {};
    }
    return {};
  }

  /// 同一次解码读取列表和来源。刷新与读取并发时，不会把旧列表配上新时间。
  static Future<
      ({
        List<Map<String, dynamic>> books,
        String? semester,
        DateTime? updatedAt
      })> loadSnapshot({String? year, String? term}) async {
    final raw = await _read(year, term);
    final rows = raw['books'];
    return (
      books: rows is List
          ? rows.whereType<Map<String, dynamic>>().toList()
          : <Map<String, dynamic>>[],
      semester: raw['semester']?.toString(),
      updatedAt: DateTime.tryParse(raw['at'].toString()),
    );
  }

  static Future<List<Map<String, dynamic>>> loadBooks(
          {String? year, String? term}) async =>
      (await loadSnapshot(year: year, term: term)).books;

  static Future<String?> loadSemester({String? year, String? term}) async =>
      (await _read(year, term))['semester']?.toString();
  static Future<DateTime?> loadUpdatedAt({String? year, String? term}) async =>
      DateTime.tryParse((await _read(year, term))['at'].toString());
}
