import 'package:xiyuan_pocket/services/storage_service.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/services/exam_plan.dart';
import 'package:xiyuan_pocket/services/exam_storage.dart';

void main() {
  final now = DateTime(2026, 12, 15, 9);
  ExamRow exam(String start, String end, {String name = '数学'}) => {
        'name': name,
        'date': '2026-12-15',
        'start_time': start,
        'end_time': end,
        'classroom': 'A,101;楼\n二层',
      };
  test('同日精确归档、交叠和首尾相接、缺失时间', () {
    final past = exam('08:00', '09:00');
    final a = exam('09:00', '10:00');
    final b = exam('09:59', '11:00');
    final c = exam('11:00', '12:00');
    final d = exam('12:00', '');
    final plan = ExamPlan([past, a, b, c, d], now);
    expect(plan.finished, {past});
    expect(plan.conflicts, {a, b});
    expect(plan.timed.keys, [a, b, c]);
  });
  test('跨日考试保留至次日结束，日历时区、换行、折行和双提醒正确', () {
    final overnight = {
      ...exam('23:00', '10:00', name: '中文考试' * 20),
      'date': '2026-12-14',
      'end_date': '2026-12-15'
    };
    final plan = ExamPlan([overnight], now);
    final ics = plan.calendar(now);
    expect(ics, contains('DTSTART:20261214T150000Z\r\nDTEND:20261215T020000Z'));
    expect(ics, contains(r'LOCATION:A\,101\;楼\n二层'));
    expect(ics, contains('TRIGGER:-P1D'));
    expect(ics, contains('TRIGGER:-PT2H'));
    expect(ics.split('\r\n').every((l) => utf8.encode(l).length <= 75), isTrue);
    expect(ics.endsWith('END:VCALENDAR\r\n'), isTrue);
  });
  test('首次查询和手动项不误报调整，考场变动会标出', () {
    final a = exam('09:00', '10:00');
    final b = {...a, 'classroom': 'B102'};
    expect(ExamPlan.changes([], [a]), isEmpty);
    expect(
        ExamPlan.changes([
          a
        ], [
          b,
          {...b, 'source': 'manual'}
        ]),
        {b});
  });
  test('教务空结果不能清除与手动考试共存的教务项', () async {
    SharedPreferences.setMockInitialValues({'user_username': 'fixture-A'});
    await ExamStorage.saveExams([exam('09:00', '10:00')]);
    await ExamStorage.addManualExam(exam('10:00', '11:00'));
    await ExamStorage.saveExams([],
        expectedOwner: await StorageService.accountOwner());
    expect(await ExamStorage.loadExams(), hasLength(2));
  });

  test('旧手动项保留，换账号与迟到的响应不会串考试', () async {
    final manual = {...exam('09:00', '11:00'), 'source': 'manual'};
    SharedPreferences.setMockInitialValues({
      'user_username': 'fixture-A',
      'exam_cache_list': jsonEncode([manual, exam('18:00', '19:00')])
    });
    expect((await ExamStorage.loadExams()).single['source'], 'manual');
    final owner = await StorageService.accountOwner();
    await ExamStorage.saveExams([exam('10:00', '11:00')]);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user_username', 'fixture-B');
    await ExamStorage.saveExams([exam('11:00', '12:00')], expectedOwner: owner);
    expect(await ExamStorage.loadExams(), isEmpty);
    await prefs.setString('user_username', 'fixture-A');
    expect(await ExamStorage.loadExams(), hasLength(2));
  });
}
