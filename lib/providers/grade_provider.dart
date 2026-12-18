import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/storage_service.dart';

/// 成绩缓存状态：**成绩数据的唯一数据源**。
///
/// 为什么要有它：
///   - 「成绩查询」页写入缓存 → 「成绩概览」页自动刷新，不必重进页面；
///   - 两个页面不再各自 `StorageService.loadGradeCache()`。
///
class GradeState {
  final List<dynamic> semesters;
  final Map<String, dynamic> summary;
  final Map<String, dynamic> student;
  final String savedAt;
  final bool loading;

  const GradeState({
    this.semesters = const [],
    this.summary = const {},
    this.student = const {},
    this.savedAt = '',
    this.loading = true,
  });

  bool get isEmpty => semesters.isEmpty;

  /// 可选学期名列表（教务格式形如 `2025-2026 第1学期`）
  List<String> get semesterNames => semesters
      .whereType<Map>()
      .map((m) => (m['name'] ?? '').toString())
      .where((n) => n.isNotEmpty)
      .toList();

  Map<String, dynamic>? semesterByName(String? name) {
    if (name == null || name.isEmpty) return null;
    for (final s in semesters) {
      if (s is Map && s['name'] == name) {
        return Map<String, dynamic>.from(s);
      }
    }
    return null;
  }
}

class GradeNotifier extends Notifier<GradeState> {
  Future<void>? _pending;
  String? _owner;
  int _revision = 0;

  @override
  GradeState build() {
    ref.onDispose(() => _revision++);
    _pending = _reload();
    return const GradeState();
  }

  Future<GradeState> ensureLoaded() async {
    await _pending;
    if (_owner != await StorageService.gradeOwner()) await load();
    return state;
  }

  Future<void> load() => _pending = _reload();

  Future<void> _reload() async {
    final revision = ++_revision;
    final owner = await StorageService.gradeOwner();
    Map<String, dynamic>? cache;
    try {
      cache = await StorageService.loadGradeCache();
    } catch (_) {
      cache = null;
    }
    final current = await StorageService.gradeOwner();
    if (revision != _revision) return;
    _owner = current;
    if (owner != current) cache = null;
    state = GradeState(
      semesters: (cache?['semesters'] as List<dynamic>?) ?? const [],
      summary: (cache?['summary'] as Map<String, dynamic>?) ?? const {},
      student: (cache?['student'] as Map<String, dynamic>?) ?? const {},
      savedAt: (cache?['saved_at'] as String?) ?? '',
      loading: false,
    );
  }

  /// 查询成功后写入缓存（唯一写入口）
  Future<void> save({
    required List<dynamic> semesters,
    String? expectedOwner,
    Map<String, dynamic>? summary,
    Map<String, dynamic>? student,
  }) async {
    final owner = expectedOwner ?? await StorageService.gradeOwner();
    if (owner == null || owner != await StorageService.gradeOwner()) return;
    final revision = ++_revision;
    final data = <String, dynamic>{
      'semesters': semesters,
      'summary': summary ?? const {},
      'student': student ?? const {},
      'saved_at': DateTime.now().toIso8601String(),
    };
    await StorageService.saveGradeCache(data, expectedOwner: owner);
    if (await StorageService.gradeOwner() != owner || revision != _revision) {
      return;
    }
    _owner = owner;
    state = GradeState(
      semesters: semesters,
      summary: summary ?? const {},
      student: student ?? const {},
      savedAt: data['saved_at'] as String,
      loading: false,
    );
  }

  Future<void> clear() async {
    final revision = ++_revision;
    await StorageService.saveGradeCache(const {});
    if (revision != _revision) return;
    state = const GradeState(loading: false);
  }
}

final gradeProvider =
    NotifierProvider<GradeNotifier, GradeState>(GradeNotifier.new);
