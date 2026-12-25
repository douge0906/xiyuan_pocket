import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/models/academic_term.dart';
import 'package:xiyuan_pocket/services/campus/campus_session.dart';
import 'package:xiyuan_pocket/services/campus/jwgl_client.dart';

CampusResponse _response(
  String body, {
  String url = 'https://example.invalid/',
}) =>
    CampusResponse(statusCode: 200, body: body, url: url);

/// 只在内存中响应请求，按地址和表单区分并发的学期查询。
class _FakeSession extends Fake implements CampusSessionBase {
  _FakeSession(this.onPost, {this.onGet});

  _FakeSession.reply(String body) : this((_, __) => _response(body));

  final CampusResponse Function(String url, Map<String, String> form) onPost;
  final CampusResponse Function(String url)? onGet;
  final gets = <String>[];
  final posts = <({String url, Map<String, String> form})>[];

  @override
  Future<CampusResponse> get(
    String url, {
    Map<String, String>? headers,
    bool followRedirects = true,
  }) async {
    gets.add(url);
    return onGet?.call(url) ?? _response('');
  }

  @override
  Future<CampusResponse> postForm(
    String url,
    Map<String, String> form, {
    Map<String, String>? headers,
    bool followRedirects = true,
  }) async {
    posts.add((url: url, form: Map.of(form)));
    return onPost(url, form);
  }
}

Matcher _throwsCampus(String message, {bool needRelogin = false}) =>
    throwsA(isA<CampusException>()
        .having((e) => e.message, 'message', message)
        .having((e) => e.needRelogin, 'needRelogin', needRelogin));

void main() {
  const unparsed = '未能解析教务返回的数据';
  for (final (name, query, key) in [
    ('queryExams', JwglClient.queryExams, 'exams'),
    ('queryTextbooks', JwglClient.queryTextbooks, 'books'),
  ]) {
    group(name, () {
      const failures = {
        '{"code":"-1","msg":"系统异常"}': '教务查询失败：系统异常',
        '{"code":"-1","msg":"系统异常","data":null}': '教务查询失败：系统异常',
        '{"code":500,"items":[]}': unparsed,
        '{"code":-1,"data":["系统异常"]}': unparsed,
        '{"code":-1,"msg":"系统异常","items":[null]}': '教务查询失败：系统异常',
        '{"status":"fail"}': unparsed,
        '{"status":"fail","message":"  查询超时  "}': '教务查询失败：查询超时',
        '{"unexpected":1}': unparsed,
        '{"data":"error"}': unparsed,
        '{"data":["unexpected"]}': unparsed,
        '"err"': unparsed,
        '123': unparsed,
        '<html>维护中</html>': '教务返回了非预期内容（可能正在维护）',
      };
      for (final entry in failures.entries) {
        test('拒绝 ${entry.key}', () async {
          final session = _FakeSession.reply(entry.key);
          await expectLater(
            query(session, '2025', '12'),
            _throwsCampus(entry.value),
          );
        });
      }

      for (final body in [
        '{"items":[]}',
        '{"items":null}',
        '{"code":"0","msg":"操作成功"}',
        '{"code":200,"message":"ok"}',
        '{"code":" 0 ","msg":"ok"}',
        '{"code":" 200 ","msg":"ok"}',
        '{"status":"success","msg":"ok"}',
        '{"status":" SUCCESS ","rows":[]}',
        '{"code":" ","data":null}',
        '{"code":0,"list":[]}',
        '{"code":"200","message":"ok"}',
        '[]',
        '{}',
      ]) {
        test('接受空结果 $body', () async {
          final result = await query(_FakeSession.reply(body), '2025', '12');
          expect(result['success'], isTrue);
          expect(result['count'], 0);
          expect(result[key], isEmpty);
        });
      }

      test('查询时重定向到登录页，要求重新登录', () async {
        final session = _FakeSession(
          (_, __) => _response('[]', url: 'https://example.invalid/login'),
        );
        await expectLater(
          query(session, '2025', '12'),
          _throwsCampus('登录已过期，请重新登录', needRelogin: true),
        );
      });
    });
  }

  group('queryExams', () {
    test('失败消息为空、非文本、HTML 或过长时使用通用提示', () async {
      for (final msg in ['  ', 500, '<b>异常</b>', '异常' * 200]) {
        final session =
            _FakeSession.reply(jsonEncode({'code': -1, 'msg': msg}));
        await expectLater(
          JwglClient.queryExams(session, '2025', '12'),
          _throwsCampus(unparsed),
        );
      }
    });

    test('按学期查询，拆分考试日期和起止时间', () async {
      const time = '2026-07-08(09:00-11:00)';
      final session = _FakeSession.reply('{"items":[{"kssj":"$time"}]}');
      final result = await JwglClient.queryExams(session, '2025', '12');
      expect(session.posts.single.form['xnm'], '2025');
      expect(session.posts.single.form['xqm'], '12');
      expect(result['semester'], '2025-2026 第2学期');
      final exam = (result['exams'] as List).single;
      expect(exam['date'], '2026-07-08');
      expect(exam['start_time'], '09:00');
      expect(exam['end_time'], '11:00');
      expect(exam['raw_time'], time);
    });

    for (final body in [
      '[null,{"kcmc":"示例课"}]',
      '{"items":[],"rows":[{"kcmc":"示例课"}]}',
      '{"items":[null],"rows":[{"kcmc":"示例课"}]}',
      '{"data":[{"kcmc":"示例课"}]}',
      '{"code":-1,"list":[{"kcmc":"示例课"}]}',
    ]) {
      test('优先读取含有效记录的列表 $body', () async {
        final result =
            await JwglClient.queryExams(_FakeSession.reply(body), '2025', '3');
        expect((result['exams'] as List).single['name'], '示例课');
      });
    }
  });

  group('queryTextbooks', () {
    test('识别教材字段别名，跳过空值并去除首尾空白', () async {
      const row = {
        'kcmc': ' ',
        'courseName': ' 示例课 ',
        'JSXM': '教师甲',
        'courseNature': '选修',
        'JCXX': '示例教材',
        'cdmc': '教室甲',
        'dinggouzt': '已订',
        'xnmmc': '2025-2026',
        'xqmmc': '2',
        'selectTime': '2026-02-01',
        'ydsjmc': '2026-02-02',
      };
      final session = _FakeSession.reply(jsonEncode([row]));
      final result = await JwglClient.queryTextbooks(session, '2025', '12');
      expect((result['books'] as List).single, {
        'name': '示例课',
        'teacher': '教师甲',
        'nature': '选修',
        'book': '示例教材',
        'classroom': '教室甲',
        'status': '已订',
        'semester': '2025-2026',
        'term': '2',
        'select_time': '2026-02-01',
        'order_time': '2026-02-02',
        'raw': row,
      });
    });

    test('JSON 为空时按 HTML 表头读取教材并跳过占位行', () async {
      const table = '''
        <table>
          <tr><th>课程名称</th><th>征订状态</th><th>教材信息</th></tr>
          <tr><td>暂无数据</td></tr>
          <tr><td>示例课</td><td>未订</td><td>教材 A &amp; B<br>上册</td></tr>
        </table>''';
      final session = _FakeSession(
        (_, __) => _response('{"items":[]}'),
        onGet: (_) => _response(table),
      );
      final result = await JwglClient.queryTextbooks(session, '2025', '12');
      final book = (result['books'] as List).single;
      expect(book['name'], '示例课');
      expect(book['status'], '未订');
      expect(book['book'], '教材 A & B 上册');
    });

    test('首个目录不可用，备用目录成功返回空时清除前一个错误', () async {
      final session = _FakeSession(
        (_, __) => _response('[]'),
        onGet: (url) {
          if (url.contains('/jwglxt/xsxk/')) throw CampusException('目录不可用');
          return _response('');
        },
      );
      final result = await JwglClient.queryTextbooks(session, '2025', '12');
      expect(session.gets.first, contains('/jwglxt/xsxk/'));
      expect(session.posts.single.url, contains('/jwglxt/xtgl/xsxk/'));
      expect(result['success'], isTrue);
      expect(result['books'], isEmpty);
    });
  });

  group('fetchGrades', () {
    const course = {
      'kcmc': '示例课甲',
      'xnm': '2025',
      'xqm': '3',
      'cj': '90',
      'xf': '3',
      'jd': '4.0',
    };

    for (final primary in ['{"items":[]}', '{"code":500}']) {
      test('主入口返回 $primary 时使用正确的备用查询地址并解析成绩', () async {
        final session = _FakeSession((url, form) {
          if (url.contains('cjcx_cxXsgrcj.html')) return _response(primary);
          if (form['xnm'] != '' || form['page'] != '1') return _response('[]');
          return _response(jsonEncode([course]));
        });
        final result = await JwglClient.fetchGrades(session);
        expect(session.posts.first.url, contains('cjcx_cxXsgrcj.html'));
        final url = session.posts
            .firstWhere((p) => p.url.contains('cjcx_cxDgXscj.html'))
            .url;
        expect('?'.allMatches(url), hasLength(1));
        final uri = Uri.parse(url);
        expect(uri.path, '/jwglxt/cjcx/cjcx_cxDgXscj.html');
        expect(uri.queryParameters['doType'], 'query');
        expect(uri.queryParameters['gnmkdm'], 'N305005');
        expect(uri.queryParametersAll['gnmkdm'], ['N305005']);
        expect(uri.queryParameters, isNot(contains('layout')));
        final semester = (result['semesters'] as List).single;
        final grade = (semester['courses'] as List).single;
        expect(grade['kcmc'], '示例课甲');
        expect(grade['cj'], '90');
        expect(grade['xf'], 3);
        expect(grade['jd'], 4);
      });
    }

    test('合并全部学期和近期补查的成绩，重复课程只保留一次', () async {
      final term = currentAcademicTerm().previous;
      final shared = {...course, 'xnm': term.xnm, 'xqm': term.xqm};
      final allTerms = [
        shared,
        {...shared, 'kcmc': '示例课乙'}
      ];
      final recentTerm = [
        shared,
        {...shared, 'kcmc': '示例课丙'}
      ];
      final session = _FakeSession((_, form) {
        if (form['page'] != '1') return _response('[]');
        if (form['xnm'] == '') return _response(jsonEncode(allTerms));
        if (form['xnm'] == term.xnm && form['xqm'] == term.xqm) {
          return _response(jsonEncode(recentTerm));
        }
        return _response('[]');
      });
      final result = await JwglClient.fetchGrades(session);
      final semester = (result['semesters'] as List).single;
      final courses = semester['courses'] as List;
      expect(
        courses.map((c) => c['kcmc']),
        unorderedEquals(['示例课甲', '示例课乙', '示例课丙']),
      );
      expect(result['summary']['count'], 3);
      expect(result['partial'], isNot(true));
    });

    test('某学期两个入口均报错时保留其他成绩并标明不完整', () async {
      final term = currentAcademicTerm().previous;
      final session = _FakeSession((_, form) {
        if (form['xnm'] == term.xnm && form['xqm'] == term.xqm) {
          return _response('{"code":500,"items":[]}');
        }
        if (form['xnm'] == '' && form['page'] == '1') {
          return _response(jsonEncode([course]));
        }
        return _response('[]');
      });
      final result = await JwglClient.fetchGrades(session);
      expect(result['success'], isTrue);
      expect(result['partial'], isTrue);
      expect(result['summary']['count'], 1);
    });

    test('用学年学期码分组，按学分加权计算学期和总绩点', () async {
      final rows = [
        course,
        {...course, 'kcmc': '示例课乙', 'xf': 1, 'jd': 2},
        {...course, 'kcmc': '示例课丙', 'xqm': '12', 'xf': 2, 'jd': 1},
      ];
      final session = _FakeSession((_, form) {
        if (form['xnm'] != '' || form['page'] != '1') return _response('[]');
        return _response(jsonEncode(rows));
      });
      final result = await JwglClient.fetchGrades(session);
      final semesters = result['semesters'] as List;
      expect({
        for (final s in semesters) s['name']: s['gpa']
      }, {
        '2025-2026 第1学期': 3.5,
        '2025-2026 第2学期': 1.0,
      });
      expect(result['summary']['total_xf'], 6);
      expect(result['summary']['gpa'], 2.667);
    });

    test('所有入口均返回空列表时查询成功且没有学期', () async {
      final result =
          await JwglClient.fetchGrades(_FakeSession.reply('{"items":[]}'));
      expect(result['success'], isTrue);
      expect(result['semesters'], isEmpty);
    });

    test('成绩查询不接受裸空对象', () async {
      await expectLater(
        JwglClient.fetchGrades(_FakeSession.reply('{}')),
        _throwsCampus(unparsed),
      );
    });
  });

  group('gradeColor', () {
    const colors = {
      '90': '#e74c3c',
      '80': '#e67e22',
      '70': '#f39c12',
      '60': '#27ae60',
      '59': '#95a5a6',
      '0': '#95a5a6',
      '92.5': '#e74c3c',
      '89.9': '#e67e22',
      '79.5': '#f39c12',
      '60.0': '#27ae60',
      '59.5': '#95a5a6',
      '85.5分': '#e67e22',
      '-1': '#95a5a6',
      null: '#333333',
      '': '#333333',
      '优秀': '#333333',
      '良好': '#333333',
      '通过': '#333333',
      '合格': '#333333',
    };
    for (final entry in colors.entries) {
      test('「${entry.key}」对应 ${entry.value}', () {
        expect(JwglClient.gradeColor(entry.key), entry.value);
      });
    }
  });
}
