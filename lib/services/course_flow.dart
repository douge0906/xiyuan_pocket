import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'course_evaluation.dart';
import 'course_portal.dart';

String _str(dynamic x) => x?.toString().trim() ?? '';
int _number(dynamic x) {
  final n = num.parse(_str(x));
  if (!n.isFinite || n != n.truncate()) throw const FormatException('学校数值格式变化');
  return n.toInt();
}

num _score(dynamic raw) {
  final n = num.tryParse(_str(raw));
  if (n == null || !n.isFinite || n < 0 || n > 100) throw '问卷分值无效，请刷新核对。';
  return n;
}

class CourseTask {
  CourseTask(this.data);
  final JsonMap data;
  String get id => _str(data['taskid']);
  int get total => int.tryParse(_str(data['evalcoursesnumber'])) ?? 0;
  int get done =>
      int.tryParse(_str(data['sl'])) ??
      (total - (int.tryParse(_str(data['sfpjwc'])) ?? total));
  String get title => _str(data['taskname']);
  String get dates => "${data['starttime']} 至 ${data['endtime']}";
  bool get active => data['currentStatus'] == '进行中';
  bool get supported =>
      data['pjfs'] == '排名打分' && _str(data['migrationstatus']) != '1';
  String get status => total > 0 && done == total
      ? '已完成'
      : active
          ? (done > 0 ? '进行中' : '未开始评价')
          : _str(data['currentStatus']);
  String get action => done == total
      ? '查看结果'
      : done > 0
          ? '继续评价'
          : '开始评价';
}

class CourseList {
  CourseList(this.task, this.snapshot);
  final CourseTask task;
  final JsonMap snapshot;
  RankPlan get ranking => RankPlan(snapshot);
  List<JsonMap> get rows => ranking.groups.expand((g) => g).toList();
  int get done => rows.where((r) => r['done'] == true).length;
  String get signature => snapshot['sig'];
}

// One page, one account and one exact school snapshot. Never used for writes
// or verification. Share pending requests as well as successful responses.
class _PreviewReads {
  _PreviewReads(this.client, this.signature);
  final CoursePortal client;
  final String signature;
  final age = Stopwatch()..start();
  final _cache = <String, Future<JsonMap>>{};
  final _waiting = Queue<Completer<void>>();
  int _slots = 6;
  bool stopped = false;
  Object? failure;

  Future<JsonMap> read(
      String path, Map<String, String> query, bool Function()? active) {
    final key = jsonEncode([path, query]);
    return _cache.putIfAbsent(key, () async {
      if (_slots > 0) {
        _slots--;
      } else {
        final turn = Completer<void>();
        _waiting.add(turn);
        await turn.future;
      }
      try {
        if (stopped || active?.call() == false) throw failure ?? '已停止。';
        return await client.read(path, query);
      } catch (e) {
        failure ??= e;
        stopped = true;
        rethrow;
      } finally {
        if (_waiting.isEmpty) {
          _slots++;
        } else {
          _waiting.removeFirst().complete();
        }
      }
    });
  }
}

typedef _Read = Future<JsonMap> Function(
    String path, Map<String, String> query);

class CourseFlow {
  CourseFlow(this.client);
  final CoursePortal client;
  _PreviewReads? _reads;

  void clearPreview() {
    _reads?.stopped = true;
    _reads = null;
  }

  _Read _previewReader(CourseList list, [bool Function()? active]) {
    if (!client.connected || list.snapshot['owner'] != client.owner.trim()) {
      clearPreview();
      throw '账号已切换，请重新连接。';
    }
    final previous = _reads;
    if (previous != null &&
        (previous.stopped ||
            previous.signature != list.signature ||
            previous.age.elapsed >= const Duration(minutes: 2))) {
      clearPreview();
    }
    final reads = _reads ??= _PreviewReads(client, list.signature);
    bool valid() =>
        !reads.stopped &&
        client.connected &&
        list.snapshot['owner'] == client.owner.trim() &&
        active?.call() != false;
    return (path, query) async {
      final data = await reads.read(path, query, valid);
      if (!valid()) throw reads.failure ?? '已停止。';
      return data;
    };
  }

  Future<List<CourseTask>> tasks() async {
    final items = maps((await client.read('getXspjtask'))['pageData'])
        .map(CourseTask.new)
        .toList();
    return [...items.where((e) => e.active), ...items.where((e) => !e.active)];
  }

  Future<CourseList> load(CourseTask task, {CourseList? verifiedRoster}) async {
    if (!task.supported || task.total <= 0) throw '仅支持按排名打分的课程任务。';
    final owner = client.owner.trim();
    if (!client.connected || owner.isEmpty || task.id.isEmpty) {
      throw '请重新连接学校并选择任务。';
    }
    final query = {'taskid': task.id};
    // Every completed ranking has all courses in the first endpoint. Reuse
    // quotas only within this validated submission and validate every row.
    final fast = verifiedRoster != null &&
        verifiedRoster.ranking.ready &&
        verifiedRoster.snapshot['owner'] == owner &&
        verifiedRoster.task.id == task.id;
    final data = await Future.wait([
      client.read('getAlreadyRankGradCourses', query),
      if (!fast) client.read('getXspjRankGradCourses', query),
      if (!fast)
        client.read('getXspjRankGrad', {'pjjsrc': task.total.toString()}),
    ], eagerError: true);
    final ranked = maps(data[0]['pageData']);
    if (fast && ranked.length != task.total) {
      throw '学校课程列表正在更新，请刷新核对。';
    }
    final pending = fast ? <JsonMap>[] : maps(data[1]['pageData']);
    final bands = fast ? verifiedRoster.ranking.bands : <JsonMap>[];
    if (!fast) {
      final rules = data.last;
      final caps = maps(rules['pjjsrc']);
      for (final band in maps(rules['pageData'])) {
        final cap = caps.singleWhere(
            (e) => _str(e['tpj_rank_grad_id']) == _str(band['id']));
        final range = "${_number(band['QSFS'])}-${_number(band['JSFS'])}";
        scoreBand(range);
        bands.add({
          'name': band['FSDMC'],
          'range': range,
          'max': _number(cap['quota'])
        });
      }
      bands.sort((a, b) =>
          scoreBand(b['range']).lower.compareTo(scoreBand(a['range']).lower));
    }
    final groups = List.generate(bands.length + 1, (_) => <JsonMap>[]);
    final keys = <String>{};
    if (client.owner.trim() != owner || !client.connected) {
      throw '账号已切换，请重新连接。';
    }
    for (final (index, source) in [...ranked, ...pending].indexed) {
      final isPending = index >= ranked.length;
      final row = JsonMap.of(source);
      if (_str(row['studentid']) != owner) {
        throw '课程学号与登录账号不符，请重新连接。';
      }
      final rowTask = _str(row['taskid']);
      if (rowTask != task.id && !(isPending && rowTask.isEmpty)) {
        throw '课程所属任务有变化，请刷新任务。';
      }
      // The school's ranking page discards the roster id. Only saved
      // rankings carry an evaluation result id. Bind new rows to this query.
      if (isPending) {
        row.remove('id');
        row['taskid'] = task.data['taskid'];
      }
      // Never discard an actual zero with a submission marker or timestamp.
      if ((isPending || _str(row['hassubmit']) == '0') &&
          num.tryParse(_str(row['totalscore'])) == 0 &&
          _str(row['commit_time']).isEmpty &&
          _str(row['hassubmit']) != '1') {
        row['totalscore'] = '';
      }
      final key = jsonEncode([
        for (final k in [
          'taskid',
          'coursecode',
          'jobnumber',
          'classno',
          'pjcoursetype'
        ])
          _str(row[k])
      ]);
      if (!keys.add(key)) throw '课程记录重复，请刷新后核对。';
      final band = _str(row['course_ranking_interval']);
      final group = 1 + bands.indexWhere((e) => e['range'] == band);
      final score = _str(row['totalscore']);
      if (_str(row['hassubmit']) == '2') throw '学校正在处理评价，请稍后刷新。';
      final done = _str(row['commit_time']).isNotEmpty ||
          _str(row['hassubmit']) == '1' ||
          score.isNotEmpty;
      if (group == 0 && (done || band.isNotEmpty)) throw '分档已变化，请刷新任务。';
      groups[group].add({
        'key': key,
        'title': row['coursename'],
        'teacher': row['teachername'],
        'band': band,
        'rank': int.tryParse(_str(row['course_ranking'])) ?? 0,
        'done': done,
        'score': score,
        'raw': row
      });
    }
    if (keys.length != task.total || bands.isEmpty) throw '课程数或分档有变化，请刷新任务。';
    for (final group in groups.skip(1)) {
      group.sort((a, b) => (a['rank'] as int).compareTo(b['rank']));
    }
    final sig = jsonEncode([
      owner,
      task.id,
      task.data['indexid'],
      bands,
      for (final g in groups)
        [
          for (final r in g)
            [
              r['key'],
              r['raw']['id'],
              r['raw']['commit_time'],
              r['raw']['pjcoursetype'],
              r['rank'],
              r['done'],
              r['score']
            ]
        ]
    ]);
    return CourseList(
        task, {'owner': owner, 'bands': bands, 'lists': groups, 'sig': sig});
  }

  static Set<int> existing(List<JsonMap> rows) {
    final used = <int>{};
    for (final row in rows.where((r) => r['done'] == true)) {
      final score = double.tryParse(_str(row['score']));
      if (score == null || !score.isFinite || score < 0 || score > 100) {
        throw '已评课程分数未知，请刷新核对。';
      }
      used.add((score * 100).round());
    }
    return used;
  }

  Future<JsonMap> _form(CourseTask task, String type, _Read read) async {
    final data = await read('getXspjTindexSystem',
        {'indexid': _str(task.data['indexid']), 'pjcoursetype': type});
    final all = maps(data['pageData']);
    if (all.isEmpty) throw '学校未返回问卷。';
    final choices = all.take(all.length - 1);
    if (all.length < 2 ||
        all.last['type'] != '问答题' ||
        choices.any((q) =>
            q['type'] != '单选题' || num.tryParse(_str(q['weight'])) != 1)) {
      throw '题型或权重已变化，暂不支持自动填分。';
    }
    return {
      'sig': jsonEncode(all),
      'raw': all,
      'titles': [for (final q in choices) q['title']],
      'prompt': all.last['title'],
      'options': [
        for (final q in choices)
          [
            for (final o in maps(q['optionarr']))
              {
                'label': o['title'],
                'points': (_score(o['score']) * 100).round()
              }
          ]
      ]
    };
  }

  // Read once per type rather than opening every teacher's questionnaire.
  Future<Map<String, JsonMap>> _forms(
      CourseTask task, List<JsonMap> rows, _Read read) async {
    final types = {for (final r in rows) _str(r['raw']['pjcoursetype'])};
    final result = await Future.wait([
      read('sysparam', const {}),
      for (final type in types) _form(task, type, read)
    ], eagerError: true);
    final rules = maps(result.first['pageData']['records']);
    int param(String key) {
      final row = rules.where((e) => e['paramcode'] == key).firstOrNull;
      return row == null ? 0 : _number(row['paramvalue']);
    }

    if (param('tpj_student_countofseconds') > 0) throw '这次学校要求计时作答，请在学校系统逐门填写。';
    final min = param('pj_evalrate_word_limit');
    return {
      for (final (index, type) in types.indexed)
        type: {...result[index + 1], 'min': min}
    };
  }

  Future<CourseDraft> manual(CourseList list, String key) async {
    if (!list.task.active || !list.ranking.ready) throw '请先完成排名。';
    final row = list.rows.singleWhere((r) => r['key'] == key);
    if (row['done'] == true) return (await revise(list, only: key)).single;
    final forms = await _forms(list.task, [row], _previewReader(list));
    final form = forms[row['raw']['pjcoursetype']]!;
    return CourseDraft(row, form,
        ScorePlan(0, List.filled((form['options'] as List).length, -1)), '');
  }

  Future<List<CourseDraft>> preview(CourseList list,
      {Map<String, CourseDraft> locked = const {}}) async {
    if (!list.task.active || !list.ranking.ready) throw '请先完成排名。';
    final pending = list.rows.where((r) => r['done'] != true).toList();
    if (pending.isEmpty) throw '没有待评课程。';
    final forms = await _forms(list.task, pending, _previewReader(list));
    final used = existing(list.rows);
    if (used.length != list.done) throw '学校存在同分记录，请先核对已评课程。';
    final fixed = <String, CourseDraft>{};
    for (final row in pending) {
      final d = locked[row['key']];
      if (d == null) continue;
      final form = forms[row['raw']['pjcoursetype']]!;
      if (d.original != null ||
          d.row['band'] != row['band'] ||
          d.row['key'] != row['key'] ||
          d.form['sig'] != form['sig']) {
        throw '手动草稿与当前问卷不一致，请重新填写。';
      }
      final bound = CourseDraft(row, form, d.plan, d.comment);
      commentPayload(bound);
      if (!used.add(d.plan.total)) throw '手动评分与其他课程同分，请先调整。';
      fixed[row['key']] = bound;
    }
    final comments = fixed.length == pending.length
        ? <String>[]
        : CourseDraft.suggestions(minLength: forms.values.first['min']);
    final batch = await CourseScoreBatch.prepare([
      for (final row in pending)
        if (!fixed.containsKey(row['key']))
          (forms[row['raw']['pjcoursetype']]!, row['band'] as String)
    ]);
    final result = <CourseDraft>[];
    for (final group in list.ranking.groups.skip(1)) {
      var ceiling = 10000;
      for (final row in group) {
        final d = fixed[row['key']];
        if (row['done'] == true || d != null) {
          final value = d?.plan.total ?? existing([row]).single;
          if (value > ceiling) throw '手动或已评得分与当前排名冲突，请先调整排名或分数。';
          if (d != null) result.add(d);
          ceiling = value - 1;
          continue;
        }
        final form = forms[row['raw']['pjcoursetype']]!;
        final plan = batch
            .options(form, row['band'])
            .where((p) => p.total <= ceiling && !used.contains(p.total))
            .firstOrNull;
        if (plan == null) throw '当前排名与保留分数无法同时满足，请调整排名或手动评分。';
        used.add(plan.total);
        ceiling = plan.total - 1;
        result.add(CourseDraft(
            row, form, plan, comments[result.length % comments.length]));
      }
    }
    return result;
  }

  // Match the original answers by question id. The server can return answers
  // in a different order and requires the existing detail ids for edits.
  Future<JsonMap> _answers(JsonMap row, _Read read) async {
    final id = _str(row['raw']['id']);
    if (row['done'] != true || (int.tryParse(id) ?? 0) <= 0) {
      throw '原评价编号缺失，请刷新学校记录。';
    }
    return read('getevaluateResultId', {'id': id});
  }

  CourseOriginal _original(JsonMap row, JsonMap form, JsonMap data) {
    final answers = maps(data['pageData']);
    final questions = maps(form['raw']);
    final byId = {for (final a in answers) _str(a['indexid']): a};
    if (answers.length != questions.length || byId.length != answers.length) {
      throw '原评价题数有变化，请在学校系统核对。';
    }
    final ids = <Object>[];
    final indices = <int>[];
    var total = 0;
    var comment = '';
    for (final (i, q) in questions.indexed) {
      final key = _str(q['indexid']);
      final a = byId.remove(key);
      if (key.isEmpty || a == null || (int.tryParse(_str(a['id'])) ?? 0) <= 0) {
        throw '无法匹配原评价，已停止。';
      }
      ids.add(a['id'] as Object);
      if (q['type'] == '问答题') {
        comment = a['index_title']?.toString() ?? '';
      } else {
        final option = _str(a['option_id']);
        final choices = maps(q['optionarr']);
        final index = choices.indexWhere((o) => _str(o['id']) == option);
        if (option.isEmpty || index < 0) throw '原选项已变化，请核对学校问卷。';
        indices.add(index);
        total += form['options'][i][index]['points'] as int;
      }
    }
    if (ids.map(_str).toSet().length != ids.length ||
        !existing([row]).contains(total)) {
      throw '原答卷与学校得分不一致，请刷新核对。';
    }
    return CourseOriginal(ids, ScorePlan(total, indices), comment);
  }

  Future<List<CourseDraft>> revise(CourseList list,
      {String? only,
      bool Function()? active,
      void Function(CourseDraft, int)? onDraft}) async {
    if (!list.task.active || !list.task.supported || !list.ranking.ready) {
      throw '当前任务未开放重新教评。';
    }
    final rows = list.rows
        .where((r) => r['done'] == true && (only == null || only == r['key']))
        .toList();
    if (rows.isEmpty) throw '没有可修改的已评课程。';
    final read = _previewReader(list, active);
    final reserved = existing(list.rows);
    if (reserved.length != list.done) throw '原评价存在重复分数，请先在学校系统核对。';
    List<String> suggestions = const [];
    final batch = CourseScoreBatch();
    final drafts = <CourseDraft>[];
    // Start templates and originals together. Allocate scores strictly in
    // ranking order, even when the last answer arrives first.
    Map<String, JsonMap>? forms;
    final answers = List<JsonMap?>.filled(rows.length, null);
    var failed = false;
    void drain() {
      final templates = forms;
      if (templates == null || failed) return;
      while (drafts.length < rows.length) {
        if (active?.call() == false) throw '已停止。';
        final i = drafts.length;
        final data = answers[i];
        if (data == null) return;
        final r = rows[i];
        final form = templates[r['raw']['pjcoursetype']]!;
        final original = _original(r, form, data);
        final plan = only == null
            ? batch
                .options(form, r['band'])
                .where((p) =>
                    p.total == original.plan.total ||
                    !reserved.contains(p.total))
                .firstOrNull
            : null;
        reserved.add(plan?.total ?? original.plan.total);
        drafts.add(CourseDraft(
            r,
            form,
            plan ?? original.plan,
            only != null
                ? original.comment
                : suggestions[drafts.length % suggestions.length],
            original: original));
        onDraft?.call(drafts.last, rows.length);
      }
    }

    try {
      await Future.wait<void>([
        _forms(list.task, rows, read).then((v) {
          if (only == null) {
            suggestions =
                CourseDraft.suggestions(minLength: v.values.first['min']);
          }
          forms = v;
          drain();
        }),
        for (final (i, row) in rows.indexed)
          _answers(row, read).then((v) {
            answers[i] = v;
            drain();
          })
      ], eagerError: true);
      return drafts;
    } catch (_) {
      failed = true;
      rethrow;
    }
  }

  Future<void> prepareReplacement(
      CourseList list, bool Function() active) async {
    if (!list.task.active || !list.task.supported || !list.ranking.ready) {
      return;
    }
    try {
      await _forms(
          list.task,
          list.rows.where((r) => r['done'] == true).toList(),
          _previewReader(list, active));
    } catch (_) {
      // Speculative read only. The foreground action handles reauthentication.
    }
  }

  // A replacement uses the new ranking and blank questionnaires. Existing
  // answer detail IDs are resolved only when the user confirms the overwrite.
  Future<List<CourseDraft>> regenerate(CourseList list, RankPlan plan) async {
    if (!list.task.active ||
        !list.task.supported ||
        !list.ranking.ready ||
        !plan.ready ||
        !plan.allowRegrade ||
        plan.signature != list.signature ||
        list.done == 0) {
      throw '请刷新后重新排序。';
    }
    final rows = list.rows.where((r) => r['done'] == true).toList();
    final forms = await _forms(list.task, rows, _previewReader(list));
    if (existing(rows).length != rows.length) throw '原评价存在重复分数，请先核对。';
    final owners = _owners(plan);
    final comments =
        CourseDraft.suggestions(minLength: forms.values.first['min']);
    final result = <CourseDraft>[];
    final batch = await CourseScoreBatch.prepare([
      for (var i = 1; i < plan.groups.length; i++)
        for (final row in plan.groups[i])
          if (row['done'] == true)
            (
              forms[row['raw']['pjcoursetype']]!,
              plan.bands[i - 1]['range'] as String
            )
    ]);
    for (var i = 1; i < plan.groups.length; i++) {
      final band = plan.bands[i - 1]['range'] as String;
      final group = plan.groups[i].where((r) => r['done'] == true).toList();
      final scores = batch.regrade(group, forms, band, owners);
      var k = 0;
      for (final (j, row) in plan.groups[i].indexed) {
        if (row['done'] != true) continue;
        final projected = {...row, 'band': band, 'rank': j + 1, 'done': false};
        final draft = CourseDraft(projected, forms[row['raw']['pjcoursetype']]!,
            scores[k++], comments[result.length % comments.length]);
        commentPayload(draft);
        result.add(draft);
      }
    }
    return result;
  }

  Map<int, String> _owners(RankPlan plan) => {
        for (var i = 1; i < plan.groups.length; i++)
          for (final row in plan.groups[i])
            if (row['done'] == true &&
                row['band'] == plan.bands[i - 1]['range'])
              existing([row]).single: row['key'] as String
      };

  Future<void> overwrite(
      CourseList list,
      RankPlan plan,
      List<CourseDraft> generated,
      bool Function() active,
      void Function(CourseList, String) confirmed,
      {void Function(String)? stage,
      Future<void> Function(CourseDraft)? beforeSave,
      Future<void> Function(CourseList, List<CourseDraft>)? checkpoint,
      void Function()? onWrite}) async {
    if (!active() ||
        client.owner.trim() != list.snapshot['owner'] ||
        !plan.allowRegrade ||
        plan.signature != list.signature ||
        !plan.ready ||
        generated.length != list.done ||
        generated.isEmpty) {
      throw '重评计划已失效。';
    }
    final expected = {for (final r in list.rows) r['key']: r};
    final scores = <int>{};
    var n = 0;
    for (var i = 1; i < plan.groups.length; i++) {
      var previous = 10001;
      for (final (j, r) in plan.groups[i].indexed) {
        final row = expected.remove(r['key']);
        if (row == null || row['done'] != r['done']) throw '排名课程已变化。';
        if (row['done'] != true) continue;
        final d = generated[n++];
        if (d.row['key'] != r['key'] ||
            d.row['rank'] != j + 1 ||
            d.row['band'] != plan.bands[i - 1]['range'] ||
            d.plan.total >= previous ||
            !scores.add(d.plan.total)) {
          throw '排名已调整，请重新生成。';
        }
        previous = d.plan.total;
        commentPayload(d);
      }
    }
    if (expected.isNotEmpty || n != generated.length) throw '排名缺少课程。';
    final order = CourseScoreBatch.writeOrder(generated, _owners(plan));
    if (order == null) throw '当前分数互相占用，请调整排名。';
    clearPreview();
    // Revalidate templates and school records before the first write.
    await Future.wait<void>([
      _validate(list),
      _forms(list.task, generated.map((d) => d.row).toList(), client.read)
          .then((forms) {
        for (final d in generated) {
          final current = forms[d.row['raw']['pjcoursetype']]!;
          if (current['sig'] != d.form['sig'] ||
              current['min'] != d.form['min']) {
            throw '学校问卷有变化，请刷新后重新生成。';
          }
        }
      }),
    ]);
    if (!active()) throw '已停止。';
    var latest = list;
    if (plan.changedFrom(list.ranking)) {
      stage?.call('正在保存并核对新排名');
      await checkpoint?.call(list, generated);
      if (!active()) throw '已停止。';
      latest = await _writeRanking(list, plan, onWrite);
    }
    final reset = {for (final row in plan.affected) row['key']};
    final baseline = {for (final r in list.rows) r['key']: r};
    for (final d in generated) {
      final row = latest.rows.singleWhere((r) => r['key'] == d.row['key']);
      final old = baseline[row['key']]!;
      if (row['band'] != d.row['band'] ||
          (reset.contains(row['key'])
              ? row['done'] == true
              : !_sameRecord(old, row))) {
        throw '学校返回的换档或原评价状态与预期不符，请刷新核对。';
      }
    }
    final ranked = latest;
    await checkpoint?.call(ranked, generated);
    for (final (i, d) in order.indexed) {
      if (!active()) throw '已停止。';
      stage?.call('正在覆盖第 ${i + 1} 门 · 已核对 $i / ${generated.length} 门');
      final row = latest.rows.singleWhere((r) => r['key'] == d.row['key']);
      final start = ranked.rows.singleWhere((r) => r['key'] == d.row['key']);
      if (!_sameRecord(start, row) ||
          jsonEncode(latest.ranking.ids) != jsonEncode(plan.ids) ||
          existing(latest.rows.where((r) => r['key'] != row['key']).toList())
              .contains(d.plan.total)) {
        throw '学校记录已变化，请刷新核对。';
      }
      final old = row['done'] == true
          ? _original(row, d.form, await _answers(row, client.read))
          : null;
      if (!active()) throw '已停止。';
      final bound = CourseDraft(row, d.form, d.plan, d.comment, original: old);
      if (bound.changed) {
        await beforeSave?.call(bound);
        if (!active()) throw '已停止。';
        onWrite?.call();
        latest = await _writeAndCheck(latest, bound);
      }
      confirmed(latest, row['key']);
    }
  }

  bool _sameRecord(JsonMap a, JsonMap b) =>
      a['done'] == b['done'] &&
      a['score'] == b['score'] &&
      a['raw']['id'] == b['raw']['id'] &&
      a['raw']['commit_time'] == b['raw']['commit_time'];

  static JsonMap _common(JsonMap row) {
    final r = row['raw'] as JsonMap;
    return {
      for (final key in [
        'classno',
        'coursecode',
        'coursename',
        'jobnumber',
        'studentid',
        'studentname',
        'taskid',
        'teachername',
        'yearterm',
        'pjcoursetype',
        'courseorgcode',
        'courseorgname'
      ])
        key: r[key],
      'tevaluateResultid': r['id'] ?? 0
    };
  }

  static List<JsonMap> rankPayload(RankPlan plan) {
    if (!plan.ready) throw '请先完成所有分档。';
    final items = <JsonMap>[];
    for (int i = 1; i < plan.groups.length; i++) {
      final range = plan.bands[i - 1]['range'];
      var rank = 0;
      for (final row in plan.groups[i]) {
        final r = row['raw'];
        final moved = r['id'] != null && range != row['band'];
        if (moved && row['done'] == true && !plan.allowRegrade) {
          throw '已评价的课程不可换档。';
        }
        items.add({
          ..._common(row),
          'course_ranking': ++rank,
          'course_ranking_interval': range,
          'evaluateResult': [],
          'totalscore': r['totalscore'] ?? '',
          'delezt': moved ? '1' : '',
          'commit_time': moved || r['id'] == null ? '' : r['commit_time']
        });
      }
    }
    return items;
  }

  static JsonMap commentPayload(CourseDraft d) {
    final answers = <JsonMap>[];
    var total = 0;
    final questions = maps(d.form['raw']);
    if (questions.length != d.plan.indices.length + 1) throw '问卷题数已变化，请重新核对。';
    for (final (i, q) in questions.indexed) {
      final text = q['type'] == '问答题';
      if (!text &&
          (d.plan.indices[i] < 0 ||
              d.plan.indices[i] >= maps(q['optionarr']).length)) {
        throw '请完成所有选择题后再提交。';
      }
      final o = text ? null : maps(q['optionarr'])[d.plan.indices[i]];
      if (!text) total += (_score(o!['score']) * 100).round();
      answers.add({
        'index_order': q['ordor'],
        'sfbt': q['isemptyed'],
        'yjzb': q['firstlevlindex'],
        'index_type': q['type'],
        'scoreActural': _score(q['score']).toStringAsFixed(2),
        'tmid': text ? d.comment : o!['id'],
        'id': d.original?.ids[i] ?? 0,
        'index_score': text ? 0 : o!['score'],
        'index_title': text ? d.comment : o!['title'],
        'indexid': q['indexid'],
        if (!text) 'option_id': o!['id']
      });
    }
    final band = scoreBand(d.row['band']);
    if ((d.row['done'] == true) != (d.original != null) ||
        !d.changed ||
        total != d.plan.total ||
        total < band.lower ||
        total > band.upper ||
        d.comment.trim().isEmpty ||
        d.comment.trim().length < d.form['min']) {
      throw '请核对选项、得分和评语字数。';
    }
    final now = DateTime.now().toUtc().add(const Duration(hours: 8));
    return {
      ..._common(d.row),
      'totalscore': total / 100,
      'commit_time': now.toString().substring(0, 19),
      'evaluateResult': answers
    };
  }

  Future<void> _validate(CourseList list) async {
    final current = (await tasks())
        .where((t) => t.id == list.task.id && t.active)
        .firstOrNull;
    if (current == null || (await load(current)).signature != list.signature) {
      throw '学校任务或课程已变化，请刷新后核对。';
    }
  }

  Future<CourseList> saveRank(
      CourseList list, RankPlan plan, bool Function() active,
      {void Function()? onWrite}) async {
    clearPreview();
    await _validate(list);
    if (!active() || list.signature != plan.signature) throw '排名已失效。';
    return _writeRanking(list, plan, onWrite);
  }

  Future<CourseList> _writeRanking(
      CourseList list, RankPlan plan, void Function()? onWrite) async {
    final payload = rankPayload(plan);
    onWrite?.call();
    await client.save(payload, ranking: true);
    final after = await load(list.task);
    if (jsonEncode(after.ranking.ids) != jsonEncode(plan.ids)) {
      throw '学校排名和预览不同，请刷新核对。';
    }
    return after;
  }

  Future<void> submit(CourseList list, List<CourseDraft> drafts,
      bool Function() active, void Function(CourseList, String) confirmed,
      {Future<void> Function(CourseDraft)? beforeSave,
      void Function()? onWrite}) async {
    if (drafts.isEmpty || !active()) throw '已停止。';
    for (final d in drafts) {
      commentPayload(d);
    }
    clearPreview();
    late Map<String, JsonMap> forms;
    await Future.wait<void>([
      _validate(list),
      _forms(list.task, drafts.map((d) => d.row).toList(), client.read)
          .then((result) {
        forms = result;
      })
    ]);
    final originals = existing(list.rows);
    final planned = <int>{};
    final keys = {for (final r in list.rows) r['key']: r};
    for (final d in drafts) {
      final form = forms[d.row['raw']['pjcoursetype']]!;
      final row = keys.remove(d.row['key']);
      if (row == null ||
          row['done'] != (d.original != null) ||
          row['band'] != d.row['band'] ||
          row['raw']['id'] != d.row['raw']['id'] ||
          row['raw']['commit_time'] != d.row['raw']['commit_time'] ||
          !planned.add(d.plan.total) ||
          (originals.contains(d.plan.total) &&
              d.original?.plan.total != d.plan.total) ||
          form['sig'] != d.form['sig'] ||
          form['min'] != d.form['min']) {
        throw '题目或分数已变化，请重新生成。';
      }
      commentPayload(d);
    }
    var latest = list;
    for (final d in drafts) {
      if (!active()) throw '已停止。';
      final row = latest.rows.singleWhere((r) => r['key'] == d.row['key']);
      final old = d.original;
      if (row['done'] != (old != null) ||
          row['band'] != d.row['band'] ||
          row['raw']['id'] != d.row['raw']['id'] ||
          row['raw']['commit_time'] != d.row['raw']['commit_time'] ||
          existing(latest.rows.where((r) => r['key'] != row['key']).toList())
              .contains(d.plan.total)) {
        throw '学校记录已变化，请刷新。';
      }
      if (old != null) {
        final current =
            _original(row, d.form, await _answers(row, client.read));
        if (!old.matches(current.plan, current.comment) ||
            jsonEncode(old.ids) != jsonEncode(current.ids)) {
          throw '原评价已被修改，请刷新核对。';
        }
        if (!active()) throw '已停止。';
      }
      await beforeSave?.call(d);
      if (!active()) throw '已停止。';
      onWrite?.call();
      latest = await _writeAndCheck(latest, d);
      confirmed(latest, d.row['key']);
    }
  }

  Future<CourseList> _writeAndCheck(
      CourseList previous, CourseDraft draft) async {
    await client.save([commentPayload(draft)], ranking: false);
    // A validated, fully ranked roster needs no new quotas or pending list.
    // Read both the score and the actual answer, including on a first save.
    // Keep the roster error if the server hasn't created the answer yet.
    final row = draft.row;
    final id = _str(row['raw']['id']);
    Object? detailError;
    Future<JsonMap?> readDetails() async {
      if ((int.tryParse(id) ?? 0) <= 0) return null;
      try {
        return await client.read('getevaluateResultId', {'id': id});
      } on CourseSessionExpired {
        rethrow;
      } catch (error) {
        detailError = error;
        return null;
      }
    }

    late CourseList latest;
    JsonMap? details;
    await Future.wait<void>([
      load(previous.task, verifiedRoster: previous).then((v) {
        latest = v;
      }),
      readDetails().then((v) {
        details = v;
      })
    ]);
    final actual = latest.rows.singleWhere((r) => r['key'] == row['key']);
    if (actual['done'] != true ||
        actual['band'] != row['band'] ||
        jsonEncode(latest.ranking.ids) != jsonEncode(previous.ranking.ids) ||
        existing([actual]).single != draft.plan.total) {
      throw '学校回读排名或分数不一致，已停止。';
    }
    if (_str(actual['raw']['id']) != id) {
      details = null;
    } else if (detailError != null) {
      throw detailError!;
    }
    final saved = _original(
        actual, draft.form, details ?? await _answers(actual, client.read));
    if (!saved.matches(draft.plan, draft.comment)) {
      throw '学校回读选项或评语不一致，已停止。';
    }
    return latest;
  }
}
