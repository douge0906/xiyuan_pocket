import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/models/credit_text.dart';
import 'package:xiyuan_pocket/models/study_models.dart';

void main() {
  test('学业明细与汇总保留教务原始小数学分', () {
    final course = StudyCourse.fromJwgl({'XF': '0.25'});
    expect(course.subtitleLine, contains('0.25学分'));
    expect(StudyCourse.fromJson(course.toJson()).credits, 0.25);
    expect(creditText(2 + 2 + course.credits * 4), '5');
    expect(creditText(0.1 + 0.2), '0.3');
    expect(creditText(0.125), '0.125');
    expect(creditText(19.75), '19.75');
  });
}
