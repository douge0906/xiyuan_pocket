import 'app_locale.dart';
import 'campus/empty_classroom_fetcher.dart';

/// 只统计教务明确返回的相邻节次。午休、晚餐、未知时段都不计入。
abstract final class ClassroomWindow {
  static (int, int)? bounds(EmptyClassroomSection s) {
    final t = RegExp(r'(\d{1,2})[:：](\d{2})').allMatches(s.time).map((m) {
      final h = int.parse(m[1]!), n = int.parse(m[2]!);
      return h < 24 && n < 60 ? h * 60 + n : -1;
    }).toList();
    if (t.length != 2 || t.first < 0 || t.last <= t.first) return null;
    return (t.first, t.last);
  }

  static List<int> select(
      List<EmptyClassroomSection> rows, DateTime now, int count) {
    final minute = now.hour * 60 + now.minute;
    final slots = [...rows]..sort((a, b) => a.index.compareTo(b.index));
    final chosen = <int>[];
    int? last;
    for (final slot in slots) {
      final span = bounds(slot);
      if (span == null || span.$2 <= minute) continue;
      if (last != null &&
          (slot.index != chosen.last + 1 ||
              span.$1 < last ||
              span.$1 - last > 35)) {
        break;
      }
      chosen.add(slot.index);
      last = span.$2;
      if (chosen.length == count) return chosen;
    }
    return [];
  }

  static String? describe(List<EmptyClassroomSection> rows, Set<int> selected,
      {DateTime? today}) {
    final slots = rows.where((r) => selected.contains(r.index)).toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    if (slots.isEmpty || slots.length != selected.length) return null;
    int? last, first;
    var minutes = 0;
    for (final (i, slot) in slots.indexed) {
      final span = bounds(slot);
      if (span == null ||
          (last != null &&
              (slot.index != slots[i - 1].index + 1 ||
                  span.$1 < last ||
                  span.$1 - last > 35))) {
        return null;
      }
      first ??= span.$1;
      last = span.$2;
      minutes += span.$2 - span.$1;
    }
    String time(int n) =>
        '${(n ~/ 60).toString().padLeft(2, '0')}:${(n % 60).toString().padLeft(2, '0')}';
    final end = last!;
    final n = today == null ? -1 : today.hour * 60 + today.minute;
    if (n >= end) return S.tr('所选时段已结束');
    return [
      '${time(first!)}–${time(end)}',
      S.trArgs('{n} 节共 {m} 分钟', {'n': slots.length, 'm': minutes}),
      if (n >= first) S.trArgs('距结束 {n} 分钟', {'n': end - n}),
    ].join(' · ');
  }
}
