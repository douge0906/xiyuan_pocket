import '../../services/course_journal.dart';
import '../../widgets/empty_state_art.dart';
import '../../widgets/style_chrome.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/course_evaluation.dart';
import '../../services/haptics.dart';
import '../../services/device_identity.dart';
import '../../services/course_flow.dart';
import '../../services/course_portal.dart';
import '../../services/storage_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_card.dart';
import '../../widgets/entry_dialog.dart';

enum _Step {
  tasks('课程评价'),
  courses('课程列表'),
  ranking('分档排名'),
  reorder('重新教评'),
  preview('核对评价');

  const _Step(this.title);
  final String title;
}

class CourseEvaluationPage extends StatefulWidget {
  const CourseEvaluationPage({super.key, this.portal});
  final CoursePortal? portal;
  @override
  State<CourseEvaluationPage> createState() => _CourseEvaluationPageState();
}

class _CourseEvaluationPageState extends State<CourseEvaluationPage> {
  static final _slot = CourseSessionSlot();
  final int accountEpoch = StorageService.accountRevision.value;
  final int epoch = DeviceIdentity.sessionGeneration;
  late CoursePortal portal = widget.portal ?? CoursePortal();
  late CourseFlow flow = CourseFlow(portal);
  bool reusable = false;
  RankPlan? replacement;
  int replaced = 0, replacing = 0;
  RankPlan? get visiblePlan => step == _Step.reorder ? replacement : rank;
  bool get sameSession =>
      widget.portal != null ||
      (epoch == DeviceIdentity.sessionGeneration &&
          accountEpoch == StorageService.accountRevision.value);
  _Step step = _Step.tasks;
  String busy = '', message = '';
  bool writing = false, stop = false, uncertain = false;
  int operation = 0;
  List<CourseTask> tasks = [];
  CourseList? list;
  int preloads = 0;
  CourseTask? preparing;
  Future<CourseList>? prepared;
  final preparedAge = Stopwatch();
  RankPlan? rank;
  List<CourseDraft> drafts = [];
  final selected = <String>{};
  bool pendingOnly = false;
  CourseJournal _journal = CourseJournal.memory();
  Map<String, dynamic> get journal => _journal.entries;
  bool _sent = false;
  final _rosterAge = Stopwatch();

  Future<void> _readJournal(CourseList data, bool Function() current) async {
    if (widget.portal != null) {
      if (list?.task.id != data.task.id) _journal = CourseJournal.memory();
      return;
    }
    final next = await CourseJournal.open(data);
    if (!current()) return;
    _journal = next;
    if (next.damaged) message = '本机草稿损坏，已读取学校最新记录。';
  }

  void _autosave() {
    unawaited(_journal.persist().catchError((Object _) {
      if (mounted && sameSession) setState(() => message = '本机草稿保存失败，请保持页面打开。');
    }));
  }

  void _remember(CourseDraft d, String state) {
    if (!sameSession || list == null) return;
    _journal.record(d, state);
    _autosave();
  }

  Future<void> _beforeSave(CourseDraft d) async {
    if (!mounted || !sameSession || stop) throw '已停止。';
    _journal.record(d, '待核对');
    await _journal.persist();
  }

  Future<void> _checkpoint(CourseList source, List<CourseDraft> items) async {
    if (!mounted || !sameSession || stop) throw '已停止。';
    final rows = {for (final r in source.rows) r['key']: r};
    for (final d in items) {
      _journal.record(d, '草稿', baseline: rows[d.row['key']]);
    }
    await _journal.persist();
  }

  void _writingStarted() => _sent = true;

  Future<void> _resumeOne(String key, Map saved) async {
    await _run('重新核对学校记录', (current) async {
      await _connect();
      if (!current()) return;
      final latest = await flow.load(list!.task);
      if (!current()) return;
      if (latest.signature != list!.signature) _resetDrafts();
      _update(latest);
      final row = latest.rows.singleWhere((r) => r['key'] == key);
      if (row['band'] != saved['band']) throw '分档已变化，请按当前档位重新填写。';
      flow.clearPreview();
      final fresh = await flow.manual(latest, key);
      if (!current()) return;
      final indices = List<int>.from(saved['indices']);
      final points = CourseDraft.points(fresh.form);
      if (!CourseJournal.sameForm(saved, fresh.form) ||
          indices.length != points.length ||
          indices.indexed.any((e) => e.$2 < 0 || e.$2 >= points[e.$1].length)) {
        throw '题目已更新，请重新填写。';
      }
      final total =
          indices.indexed.fold<int>(0, (n, e) => n + points[e.$1][e.$2]);
      final range = scoreBand(row['band']);
      if (total != saved['score'] ||
          total < range.lower ||
          total > range.upper) {
        throw '分档或选项已变化，请重新填写。';
      }
      final d = CourseDraft(
          row, fresh.form, ScorePlan(total, indices), saved['comment'],
          original: fresh.original);
      if (fresh.original?.matches(d.plan, d.comment) == true) {
        _remember(d, '已核对');
        manualDrafts.remove(key);
        drafts.removeWhere((item) => item.row['key'] == key);
        selected.remove(key);
        message = '学校答卷与本机草稿一致，已核对，无需重复提交。';
        return;
      }
      if (!CourseJournal.unchanged(row, saved)) {
        throw '学校记录已变更，未覆盖。请点课程查看当前评价。';
      }
      if (CourseFlow.existing(
              latest.rows.where((r) => r['key'] != key).toList())
          .contains(total)) {
        throw '该分数仍被占用，请先恢复其他课程或手动调整评分。';
      }
      manualDrafts[key] = d;
      _showDrafts([d]);
      uncertain = false;
      message = '已重新读取学校记录，请核对本门评价后再确认。';
    });
  }

  Widget _records(CourseList data) => ExpansionTile(
          key: PageStorageKey((
            'journal',
            data.task.id,
            journal.values.where((e) => e['state'] == '待核对').length
          )),
          initiallyExpanded: journal.values.any((e) => e['state'] == '待核对'),
          title: const Text('完成记录与本机草稿'),
          subtitle: journal.values.any((e) => e['state'] == '待核对')
              ? const Text('有提交尚未核实，点「核对结果」只读取学校记录')
              : null,
          children: [
            for (final row in data.rows)
              if (row['done'] == true || journal[row['key']] is Map)
                Builder(builder: (context) {
                  final entry = journal[row['key']];
                  final saved = entry is Map ? entry : const {};
                  final check = saved['state'] == '待核对';
                  final retry = saved['indices'] is List &&
                      saved['band'] == row['band'] &&
                      (check || CourseJournal.unchanged(row, saved)) &&
                      data.task.active;
                  return ListTile(
                      title: Text(row['title']),
                      subtitle: Text([
                        if (row['done'] == true) '学校已完成 · ${row['score']} 分',
                        if (saved.isNotEmpty)
                          '本机${saved['state']} · ${saved['at']}'
                      ].join('\n')),
                      trailing: retry
                          ? TextButton(
                              onPressed: () => _resumeOne(row['key'], saved),
                              child: Text(check ? '核对结果' : '恢复草稿'))
                          : null);
                }),
          ]);

  final manualDrafts = <String, CourseDraft>{};
  bool get revising => drafts.isNotEmpty && drafts.first.original != null;
  String search = '';

  void _resetDrafts() {
    drafts = [];
    manualDrafts.clear();
    selected.clear();
    pendingOnly = false;
  }

  @override
  void initState() {
    super.initState();
    if (widget.portal == null) {
      StorageService.accountRevision.addListener(_accountChanged);
    }
    _refresh();
  }

  void _accountChanged() {
    if (!mounted || sameSession) return;
    operation++;
    flow.clearPreview();
    portal.close();
    _slot.clear();
    setState(() {
      tasks = [];
      list = null;
      preparing = null;
      prepared = null;
      _journal = CourseJournal.memory();
      _resetDrafts();
      rank = null;
      replacement = null;
      step = _Step.tasks;
      writing = false;
      busy = '';
      message = '账号已变化，请退出课程评价重新进入。';
    });
  }

  @override
  void dispose() {
    StorageService.accountRevision.removeListener(_accountChanged);
    operation++;
    flow.clearPreview();
    if (preloads > 0) {
      // A speculative roster request may still be using this connection.
      reusable = false;
    }
    if (widget.portal == null &&
        sameSession &&
        reusable &&
        busy.isEmpty &&
        !uncertain) {
      _slot.put(portal, epoch);
    } else {
      portal.close();
    }
    super.dispose();
  }

  void _back() {
    if (writing) return;
    operation++;
    setState(() {
      if (busy.isNotEmpty) flow.clearPreview();
      replacement = null;
      busy = '';
      message = step == _Step.ranking && rank!.changedFrom(list!.ranking)
          ? '排名草稿已保留，当前仍按学校原排名计分。'
          : '';
      step = switch (step) {
        _Step.preview || _Step.ranking || _Step.reorder => _Step.courses,
        _ => _Step.tasks
      };
    });
  }

  Future<void> _run(
      String label, Future<void> Function(bool Function() current) work,
      {bool write = false}) async {
    if (!mounted || busy.isNotEmpty) return;
    final id = ++operation;
    bool current() => mounted && operation == id && sameSession;
    if (!sameSession) {
      setState(() => message = '账号已变化，请退出课程评价重新进入。');
      return;
    }
    setState(() {
      busy = label;
      message = '';
      writing = write;
      _sent = false;
      stop = false;
    });
    try {
      try {
        if (write && widget.portal == null) {
          final cfg = await StorageService.loadUserConfig();
          if (cfg.username.trim() != portal.owner) throw '当前账号已变化。';
          if (!current()) return;
          if (!portal.connected) await _connect();
          if (!current() || stop) return;
        }
        await work(current);
      } on CourseSessionExpired {
        // Only replay reads. An unanswered save may already have succeeded.
        if (_sent || !current() || stop) throw '学校会话已失效，请刷新核对。';
        flow.clearPreview();
        setState(() => busy = '正在重新连接学校');
        await _connect();
        if (current() && !stop) {
          setState(() => busy = label);
          await work(current);
        }
      }
    } catch (e) {
      if (current()) {
        message = CourseResponse.describe(e, busy);
        if (_sent) {
          uncertain = true;
          if (step == _Step.reorder) {
            message = '学校已核对 $replaced 门。$message';
            _resetDrafts();
            step = _Step.courses;
            replacement = null;
          }
          final pending =
              journal.values.where((e) => e['state'] == '待核对').length;
          message += pending > 0 ? ' 有 $pending 门待核对，请刷新查看。' : ' 已停止，请刷新核对。';
        }
      }
    } finally {
      if (mounted && operation == id) {
        setState(() {
          if (!sameSession) {
            tasks = [];
            list = null;
            _resetDrafts();
            step = _Step.tasks;
            message = '账号已变化，请退出课程评价重新进入。';
          }

          busy = '';
          writing = false;
        });
      }
    }
  }

  Future<void> _connect() async {
    if (portal.connected) return;
    final attempt = operation;
    final before = busy;
    bool active() => mounted && sameSession && operation == attempt;
    final cfg = await StorageService.loadUserConfig();
    final owner = cfg.username.trim();
    var password = cfg.password;
    if (!active()) return;
    if (owner.isEmpty) throw '请先登录学校账号。';
    if (portal.owner.isNotEmpty && owner != portal.owner) {
      throw '账号已切换，请退出课程评价重新进入。';
    }
    if (!sameSession) throw '账号已切换。';
    reusable = password.isNotEmpty && widget.portal == null;
    if (reusable && portal.owner.isEmpty) {
      final cached = _slot.take(owner, epoch);
      if (cached != null) {
        portal.close();
        portal = cached;
        flow = CourseFlow(portal);
        return;
      }
    }
    if (password.isEmpty && mounted) {
      var value = "";
      password = await showDialog<String>(
              context: context,
              builder: (c) => EntryDialog(
                      title: '统一身份认证',
                      action: '登录',
                      onSave: () => Navigator.pop(c, value),
                      children: [
                        const Text('密码仅用于本次登录。'),
                        TextField(
                            onChanged: (v) => value = v,
                            obscureText: true,
                            decoration: EntryDialog.field(c, '学校密码'))
                      ])) ??
          '';
    }
    if (password.isEmpty) throw '已取消登录。';

    flow.clearPreview();
    prepared = null;
    preparing = null;
    if (!active()) return;
    await portal.login(owner, password, onStage: (stage) {
      if (!active()) throw '已取消连接。';
      setState(() => busy = stage);
    });
    if (active()) setState(() => busy = before);
  }

  Future<void> _refresh() =>
      _run(portal.connected ? '正在刷新任务' : '正在连接学校', (current) async {
        await _connect();
        if (!current()) return;
        flow.clearPreview();
        prepared = null;
        preparing = null;
        setState(() => busy = '正在读取教评任务');
        final fresh = await flow.tasks();
        if (!current()) return;
        tasks = fresh;
        if (step != _Step.tasks && list != null) {
          final task = fresh
              .where((t) => t.id == list!.task.id && t.supported)
              .firstOrNull;
          if (task != null) {
            await _load(task, current);
            return;
          }
          step = _Step.tasks;
        }
        list = null;
        final open =
            fresh.where((t) => t.active && t.supported && t.total > 0).toList();
        // Only prepare the sole active task. The task cards stay interactive.
        if (open.length == 1 && !uncertain) {
          preparing = open.single;
          preparedAge
            ..reset()
            ..start();
          final pending = flow.load(open.single);
          prepared = pending;
          preloads++;
          // A tap joins this exact future, including any error. A later
          // tap after a failed preload starts a fresh request.
          unawaited(pending.then<void>((_) {
            preloads--;
          }, onError: (Object error) {
            preloads--;
            if (identical(pending, prepared)) prepared = null;
          }));
        }
      });

  void _update(CourseList value) {
    list = value;
    _rosterAge
      ..reset()
      ..start();
    value.task.data['sl'] = value.done;
    rank = value.ranking;
  }

  Future<void> _load(CourseTask task, bool Function() current) async {
    setState(() => busy = '正在读取课程与分档');
    final early = identical(task, preparing) &&
            preparedAge.elapsed < const Duration(seconds: 45)
        ? prepared
        : null;
    prepared = null;
    preparing = null;
    final preview = await early;
    if (!current()) return;
    if (!portal.connected) throw const CourseSessionExpired();
    final next = preview ?? await flow.load(task);
    if (!current()) return;
    await _readJournal(next, current);
    if (!current()) return;
    final same = next.signature == list?.signature;
    final previous = rank;
    _update(next);
    if (!same || uncertain) {
      _resetDrafts();
      search = '';
    } else {
      rank = previous;
    }
    uncertain = false;
    step = _Step.courses;
  }

  Future<void> _open(CourseTask task, {bool again = false}) async {
    if (busy.isNotEmpty) return;
    if (list?.task == task &&
        !uncertain &&
        portal.connected &&
        _rosterAge.elapsed < const Duration(seconds: 45)) {
      setState(() => step = _Step.courses);
    } else {
      await _run('正在读取课程与分档', (current) async {
        await _connect();
        if (current()) await _load(task, current);
      });
    }
    if (mounted &&
        again &&
        step == _Step.courses &&
        list?.task == task &&
        list!.done == task.total &&
        list!.ranking.ready) {
      _reorder();
    }
  }

  Future<bool> _confirm(String title, String label, String note) async {
    return await showDialog<bool>(
            context: context,
            builder: (c) => EntryDialog(
                title: title,
                action: label,
                onSave: () => Navigator.pop(c, true),
                children: [Text(note)])) ==
        true;
  }

  Future<void> _saveRank() async {
    if (!rank!.changedFrom(list!.ranking)) {
      setState(() {
        step = _Step.courses;
        message = '排名与学校一致，无需重复保存。';
      });
      return;
    }
    final affected = rank!.affected;
    final warning = affected.isEmpty
        ? '已评课程保留原档。'
        : '以下 ${affected.length} 门已评课程将换档，学校可能清除原评价，需要重新填写。\n${affected.map((r) => "${r['title']} · ${r['teacher']}").join('\n')}\n';
    if (!await _confirm('保存排名', affected.isEmpty ? '确认保存' : '确认换档并重新评价',
            '$warning保存后将清空本地草稿。') ||
        !mounted) {
      return;
    }
    await _run('正在核对并保存排名', (current) async {
      final next =
          await flow.saveRank(list!, rank!, current, onWrite: _writingStarted);
      if (!current()) return;
      _update(next);
      _resetDrafts();
      _journal.clearDrafts();
      await _journal.persist();
      if (!current()) return;
      step = _Step.courses;
      message = next.done == next.task.total ? '排名已保存。' : '排名已保存，可开始一键教评。';
    }, write: true);
  }

  void _showDrafts(List<CourseDraft> values) {
    drafts = values;
    for (final d in values) {
      if (d.changed) {
        _journal.record(d, '草稿');
      }
    }
    _autosave();
    selected
      ..clear()
      ..addAll(
          values.where((d) => d.changed).map((d) => d.row['key'] as String));
    step = _Step.preview;
    message = '';
  }

  Future<void> _preview() async {
    final source = list;
    if (source == null || !sameSession || busy.isNotEmpty) return;
    final hasSaved = source.rows.any((row) {
      final item = journal[row['key']];
      return row['done'] != true &&
          item is Map &&
          item['indices'] != null &&
          !manualDrafts.containsKey(row['key']);
    });
    if (hasSaved) {
      final replace = await _confirm('保留已有草稿？', '重新生成',
          '本机有尚未核对的评价。重新生成会替换对应草稿。如需继续填写，请取消并打开「完成记录与本机草稿」。');
      if (!replace || !mounted || !identical(source, list) || !sameSession) {
        return;
      }
    }
    await _run('正在计算分档内可用分数', (current) async {
      await _connect();
      if (!current()) return;
      final result = await flow.preview(list!, locked: manualDrafts);
      if (current()) {
        _showDrafts(result);
      }
    });
  }

  void _reorder() {
    if (busy.isNotEmpty || uncertain || !sameSession) return;
    final source = list!;
    setState(() {
      step = _Step.reorder;
      replacement = source.ranking..allowRegrade = true;
      message = '';
      replaced = 0;
      replacing = source.done;
    });
    unawaited(flow.prepareReplacement(
        source, () => mounted && sameSession && identical(source, list)));
  }

  Future<String?> _editComment(BuildContext context, CourseDraft draft) {
    var value = draft.comment;
    final min = draft.form['min'] as int;
    return showDialog<String>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (c, update) => EntryDialog(
                    title: '修改评语',
                    action: '保留评语',
                    pinActionAboveKeyboard: true,
                    onSave: () {
                      if (value.trim().isNotEmpty &&
                          value.trim().length >= min) {
                        Navigator.pop(c, value.trim());
                      }
                    },
                    error: value.trim().isEmpty || value.trim().length < min
                        ? '请按学校要求填写评语'
                        : null,
                    children: [
                      TextFormField(
                          initialValue: draft.comment,
                          minLines: 3,
                          maxLines: 7,
                          maxLength: 2000,
                          decoration: EntryDialog.field(
                              c, min > 0 ? '评语至少 $min 字' : '请填写评语'),
                          onChanged: (v) => update(() => value = v))
                    ])));
  }

  Future<void> _replace() async {
    final source = list!;
    final plan = replacement!;
    List<CourseDraft>? generated;
    await _run('正在按新排名生成评价', (current) async {
      await _connect();
      if (!current()) return;
      final result = await flow.regenerate(source, plan);
      if (current()) generated = result;
    });
    final items = generated;
    if (items == null ||
        !mounted ||
        step != _Step.reorder ||
        !identical(replacement, plan)) {
      return;
    }
    final affected = plan.affected.length;
    final approved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialog) => StatefulBuilder(
            builder: (dialog, update) => EntryDialog(
                  title: '重新教评 · ${items.length} 门',
                  action: '确认覆盖',
                  onSave: () => Navigator.pop(dialog, true),
                  children: [
                    const Text('确认后将保存新排名并覆盖已评课程。待评课程只调整排名。点开课程可逐题核对。'),
                    if (affected > 0)
                      Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text('$affected 门换档，学校可能先清空这些原评价。中断后请刷新核对。',
                              style: TextStyle(color: context.dangerColor))),
                    for (final d in items)
                      ExpansionTile(
                        key: PageStorageKey(('review', d.row['key'])),
                        tilePadding: EdgeInsets.zero,
                        title: Text("${d.row['title']} · ${d.row['teacher']}"),
                        subtitle: Text(
                            "档内第 ${d.row['raw']['course_ranking']} → ${d.row['rank']} 名  ·  ${d.row['score']} → ${courseScore(d.plan.total)} 分\n${d.comment}"),
                        children: [
                          for (final (i, choice) in d.plan.indices.indexed)
                            ListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                title: Text("${i + 1}. ${d.form['titles'][i]}"),
                                subtitle: Text(
                                    "${d.form['options'][i][choice]['label']} · ${courseScore(d.form['options'][i][choice]['points'])} 分")),
                          TextButton.icon(
                              onPressed: () async {
                                final text = await _editComment(dialog, d);
                                if (text != null && dialog.mounted) {
                                  update(() => d.comment = text);
                                }
                              },
                              icon: const Icon(Icons.edit_outlined),
                              label: const Text('修改评语'))
                        ],
                      ),
                  ],
                )));
    if (approved != true ||
        !mounted ||
        step != _Step.reorder ||
        !identical(plan, replacement)) {
      return;
    }
    await _run('正在核对排名和问卷', (current) async {
      await flow.overwrite(
          source,
          plan,
          items,
          () => current() && !stop,
          (next, key) {
            if (!current()) return;
            setState(() {
              _update(next);
              _remember(items.singleWhere((v) => v.row['key'] == key), '已核对');
              busy = '学校已核对 ${++replaced} / ${items.length} 门';
            });
          },
          onWrite: _writingStarted,
          beforeSave: _beforeSave,
          checkpoint: _checkpoint,
          stage: (label) {
            if (current()) setState(() => busy = label);
          });
      if (!current()) return;
      _resetDrafts();
      step = _Step.courses;
      replacement = null;
      message = '重新教评完成，学校已核对 $replaced 门。';
    }, write: true);
  }

  Future<void> _manual(JsonMap row) async {
    final key = row['key'] as String;
    CourseDraft? draft = manualDrafts[key];
    if (draft == null) {
      await _run(row['done'] ? '正在读取原评价' : '正在打开问卷', (current) async {
        await _connect();
        if (!current()) return;
        final value = await flow.manual(list!, key);
        if (current()) draft = value;
      });
    }
    if (draft != null && mounted) await _edit(draft!, single: true);
  }

  Future<void> _submit() async {
    final picked = drafts
        .where((d) => d.changed && selected.contains(d.row['key']))
        .toList();
    if (picked.isEmpty) return;
    final again = revising;
    Set<int> scores;
    try {
      scores = CourseFlow.existing(list!.rows);
    } on String catch (e) {
      setState(() => message = e);
      return;
    }
    final planned = <int>{};
    for (final d in picked) {
      if (!planned.add(d.plan.total) ||
          (scores.contains(d.plan.total) &&
              d.plan.total != d.original?.plan.total)) {
        setState(() => message = "${d.row['title']} 的分数重复，请点开调整。");
        return;
      }
    }
    final details = picked
        .map((d) =>
            "${d.row['title']} · ${d.row['teacher']}\n${again ? '${courseScore(d.original!.plan.total)} → ' : ''}${courseScore(d.plan.total)} 分")
        .join('\n\n');
    if (!await _confirm(
            again ? '重新教评 · ${picked.length} 门' : '提交 ${picked.length} 份课程评价',
            again ? '确认覆盖所选评价' : '确认提交',
            "${again ? '仅覆盖以下课程的原选项和评语，其他课程保持不变。' : '请确认选项和评语符合实际感受。'}\n\n$details") ||
        !mounted) {
      return;
    }
    await _run('正在核对任务', (current) async {
      var count = 0;
      await flow.submit(
          list!,
          picked,
          () => current() && !stop,
          (next, key) {
            if (!current()) return;
            setState(() {
              _update(next);
              _remember(picked.singleWhere((v) => v.row['key'] == key), '已核对');
              selected.remove(key);
              manualDrafts.remove(key);
              drafts.removeWhere((d) => d.row['key'] == key);
              busy = '学校已核对 ${++count} / ${picked.length} 份';
            });
          },
          onWrite: _writingStarted,
          beforeSave: (draft) async {
            if (current()) {
              setState(() => busy =
                  '正在提交第 ${count + 1} 门 · 已核对 $count / ${picked.length} 门');
            }
            await _beforeSave(draft);
          });
      if (!current()) return;
      step = _Step.courses;
      pendingOnly = false;
      message = again
          ? '已核对 $count 份新评价。'
          : '学校已确认 $count 份评价，还剩 ${list!.task.total - list!.done} 门。';
    }, write: true);
  }

  Future<void> _edit(CourseDraft draft, {bool single = false}) async {
    Set<int> used;
    try {
      used = CourseFlow.existing(
          list!.rows.where((r) => r['key'] != draft.row['key']).toList());
    } on String catch (e) {
      setState(() => message = e);
      return;
    }
    if (!single) {
      used.addAll(drafts
          .where((d) => d != draft && selected.contains(d.row['key']))
          .map((d) => d.plan.total));
    }
    final value = await showDialog<CourseDraft>(
        context: context,
        barrierDismissible: false,
        builder: (c) => _Review(draft, used, single));
    if (value == null || !mounted || !sameSession) return;
    setState(() {
      final key = draft.row['key'] as String;
      manualDrafts[key] = value;
      if (single) {
        _showDrafts([value]);
      } else {
        _remember(value, '草稿');
        drafts[drafts.indexOf(draft)] = value;
        if (value.changed) {
          selected.add(key);
        } else {
          selected.remove(key);
        }
      }
    });
  }

  Widget _card(Widget child) => AppCard(
      radius: AppTheme.radiusMd,
      margin: const EdgeInsets.only(bottom: 10),
      child: child);

  Future<void> _openSchool() async {
    try {
      if (await launchUrl(
          Uri.parse('${CoursePortal.origin}${CoursePortal.root}/xssy/'),
          mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {}
    if (mounted) setState(() => message = '无法打开浏览器，请从学校门户进入教学质量保障系统。');
  }

  Widget _progress(CourseTask task) {
    final ratio =
        task.total == 0 ? 0.0 : (task.done / task.total).clamp(0.0, 1.0);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(task.title, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      Text(task.dates, style: TextStyle(color: context.textSecondary)),
      const SizedBox(height: 14),
      LinearProgressIndicator(
          value: ratio, borderRadius: BorderRadius.circular(6), minHeight: 6),
      const SizedBox(height: 8),
      Text('${task.status}  ·  已完成 ${task.done} / ${task.total} 门',
          style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w600)),
    ]);
  }

  List<Widget> _tasks() => [
        if (busy.isEmpty && message.isNotEmpty && sameSession) ...[
          FilledButton.icon(
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
              label: const Text('重新读取任务')),
          TextButton.icon(
              onPressed: _openSchool,
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('打开学校原站')),
        ],
        if (tasks.isEmpty && busy.isEmpty && message.isEmpty)
          const AppEmptyState(
              variant: EmptyArtVariant.todo, title: '暂无课程评价任务'),
        for (final task in tasks)
          _card(Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _progress(task),
                    if (task.active && task.total > 0) ...[
                      const SizedBox(height: 12),
                      if (task.supported && task.done == task.total)
                        Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 8,
                            children: [
                              OutlinedButton(
                                  onPressed: () => _open(task),
                                  child: Text(task.action)),
                              FilledButton(
                                  onPressed: () => _open(task, again: true),
                                  child: const Text('重新教评'))
                            ])
                      else if (task.supported)
                        FilledButton(
                            onPressed: () => _open(task),
                            child: Text(task.action))
                      else
                        const Text('该任务不采用排名打分，请在教学质量保障系统填写。'),
                    ]
                  ])))
      ];
  List<Widget> _courses(CourseList data) {
    final rows = data.rows;
    final remaining = rows.length - data.done;
    final ready = data.ranking.ready;
    final filtered = rows
        .where((r) =>
            (!pendingOnly || !r['done']) &&
            "${r['title']} ${r['teacher']}"
                .toLowerCase()
                .contains(search.toLowerCase()))
        .toList();
    return [
      _card(Padding(
          padding: const EdgeInsets.all(16), child: _progress(data.task))),
      if (data.done > 0 || journal.isNotEmpty) _records(data),
      if (data.task.active) ...[
        if (rows.length > 5)
          TextFormField(
              key: ValueKey(data.task.id),
              initialValue: search,
              decoration:
                  EntryDialog.field(context, '查找课程或教师', icon: Icons.search),
              onChanged: (v) => setState(() => search = v.trim())),
        Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (remaining > 0)
                FilterChip(
                    label: Text('只看待评 $remaining'),
                    selected: pendingOnly,
                    onSelected: (v) => setState(() => pendingOnly = v)),
              if (data.done > 0 && remaining > 0 && ready)
                TextButton.icon(
                    onPressed: _reorder,
                    icon: const Icon(Icons.edit_note),
                    label: const Text('重新教评')),
              TextButton.icon(
                  onPressed: () => setState(() {
                        step = _Step.ranking;
                        message = '';
                      }),
                  icon: const Icon(Icons.swap_vert),
                  label: Text(ready ? '调整排名' : '分档排名'))
            ]),
        if (ready)
          Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                  remaining == 0
                      ? '点课程可单独修改。重新教评可重新排序并覆盖已评课程。'
                      : '点课程可逐题填写或修改。一键教评仅处理待评课程。',
                  style: TextStyle(color: context.textSecondary))),
        if (drafts.isNotEmpty)
          OutlinedButton.icon(
              icon: const Icon(Icons.history),
              onPressed: () => setState(() {
                    step = _Step.preview;
                    message = '';
                  }),
              label: const Text('继续核对草稿')),
      ],
      if (filtered.isEmpty)
        const AppEmptyState(
            variant: EmptyArtVariant.search, title: '没有匹配的课程', compact: true),
      for (final row in filtered)
        _card(ListTile(
          title: Text(row['title']),
          subtitle: Text(
              "${row['teacher']} · ${row['band'] == '' ? '待分档' : row['band'] + ' 分'}${manualDrafts.containsKey(row['key']) ? ' · 有草稿' : ''}"),
          trailing: Text(
              row['done']
                  ? "${row['score']} 分\n${data.task.active ? '修改评价' : '已完成'}"
                  : ready
                      ? '填写评价'
                      : '待排名',
              textAlign: TextAlign.end,
              style: TextStyle(color: Theme.of(context).colorScheme.primary)),
          onTap: !data.task.active
              ? null
              : () =>
                  ready ? _manual(row) : setState(() => step = _Step.ranking),
        ))
    ];
  }

  List<Widget> _reorderPage() => [
        Text('长按拖动或点右侧菜单调整顺序。按新排名为 ${list!.done} 门已评课程重新打分，确认后覆盖。'),
        Wrap(alignment: WrapAlignment.end, children: [
          TextButton(
              onPressed: () => setState(() {
                    replacement = list!.ranking..allowRegrade = true;
                    message = '';
                  }),
              child: const Text('恢复学校排名')),
          if (list!.done > 1)
            FilledButton.tonalIcon(
                onPressed: () => setState(() {
                      replacement!.shuffleCompleted();
                      message = '';
                    }),
                icon: const Icon(Icons.shuffle_rounded),
                label: const Text('一键重排')),
        ]),
        RankEditor(
            plan: replacement!,
            changed: () => setState(() {
                  message = '';
                })),
      ];

  List<Widget> _ranking() => [
        const Text('长按课程拖动排序或换档，满档时与落点课程交换。也可以点右侧菜单调整。'),
        if (list!.done > 0)
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('允许已评课程换档'),
              subtitle: Text(rank!.affected.isEmpty
                  ? '换档后可能需要重新填写'
                  : '已调整 ${rank!.affected.length} 门已评课程，关闭将恢复学校排名'),
              value: rank!.allowRegrade,
              onChanged: (v) => setState(() {
                    if (!v && rank!.affected.isNotEmpty) rank = list!.ranking;
                    if (v) {
                      rank!.allowRegrade = true;
                    } else {
                      rank!.lockRegrades();
                    }
                    message = '';
                  })),
        Wrap(alignment: WrapAlignment.end, children: [
          TextButton(
              onPressed: () => setState(() => rank = list!.ranking),
              child: const Text('恢复学校排名')),
          if (list!.done < list!.task.total)
            FilledButton.tonal(
                onPressed: () => setState(() {
                      message =
                          rank!.assign() ? '已分档，请核对后保存。' : '可用名额不足，请核对学校规则。';
                    }),
                child: const Text('一键排名'))
        ]),
        RankEditor(
            plan: rank!,
            changed: () => setState(() {
                  message = '';
                })),
      ];
  List<Widget> _review() {
    final modified = drafts.where((d) => d.changed).toList();
    final all = modified.isNotEmpty && selected.length == modified.length;
    return [
      Text(revising
          ? '仅在确认后覆盖勾选的原评价。点课程可修改选项、评语或恢复原答卷。'
          : '点课程可修改选项和评语。只会提交勾选的课程。'),
      Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('已选 ${selected.length} / ${drafts.length} 门'),
            TextButton(
                onPressed: modified.isEmpty
                    ? null
                    : () => setState(() {
                          selected.clear();
                          if (!all) {
                            selected.addAll(
                                modified.map((d) => d.row['key'] as String));
                          }
                        }),
                child: Text(all ? '取消全选' : '全部选择'))
          ]),
      for (final d in drafts)
        _card(ListTile(
          contentPadding: const EdgeInsets.only(right: 12),
          leading: Checkbox(
              value: selected.contains(d.row['key']),
              onChanged: !d.changed
                  ? null
                  : (v) => setState(() {
                        if (v == true) {
                          selected.add(d.row['key']);
                        } else {
                          selected.remove(d.row['key']);
                        }
                      })),
          title: Text("${d.row['title']} · ${d.row['teacher']}"),
          subtitle:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 4),
            Text(
                "${d.original == null ? '' : '原分 ${courseScore(d.original!.plan.total)} → '}${courseScore(d.plan.total)} 分${d.changed ? '' : ' · 未修改'}",
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.primary)),
            const SizedBox(height: 4),
            Text(d.comment)
          ]),
          onTap: () => _edit(d),
        ))
    ];
  }

  Widget? _action() {
    if (uncertain && step != _Step.tasks) {
      return FilledButton(onPressed: _refresh, child: const Text('刷新学校记录'));
    }
    if (step == _Step.reorder) {
      return FilledButton(
          onPressed: replacement!.ready ? _replace : null,
          child: const Text('重新生成并覆盖'));
    }
    if (step == _Step.ranking) {
      return FilledButton(
          onPressed: rank!.ready ? _saveRank : null, child: const Text('保存排名'));
    }
    if (step == _Step.preview) {
      return FilledButton(
          onPressed: selected.isEmpty ? null : _submit,
          child: Text(revising
              ? '重新提交（${selected.length}）'
              : '提交所选（${selected.length}）'));
    }
    if (step == _Step.courses && list!.task.active) {
      if (!list!.ranking.ready) {
        return FilledButton(
            onPressed: () => setState(() => step = _Step.ranking),
            child: const Text('开始排名'));
      }
      return FilledButton(
          onPressed: list!.done == list!.task.total ? _reorder : _preview,
          child: Text(list!.done == list!.task.total ? '重新教评' : '一键教评'));
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final root = step == _Step.tasks;
    final action = _action();
    return PopScope(
        canPop: root,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && !root) _back();
        },
        child: StyledPageScaffold(
            appBar: AppBar(
                backgroundColor: context.styledBarColor,
                scrolledUnderElevation: 0,
                centerTitle: true,
                title: Text(
                    step == _Step.preview && revising ? '重新教评' : step.title),
                leading: root ? null : BackButton(onPressed: _back),
                actions: [
                  if (step == _Step.ranking || step == _Step.reorder)
                    IconButton(
                        tooltip: '撤销上一步',
                        onPressed: !visiblePlan!.canUndo ||
                                busy.isNotEmpty ||
                                uncertain
                            ? null
                            : () => setState(() {
                                  visiblePlan!.undo();
                                  message = '';
                                }),
                        icon: const Icon(Icons.undo_rounded)),
                  if (root || step == _Step.courses)
                    IconButton(
                        tooltip: '刷新任务',
                        onPressed: busy.isEmpty ? _refresh : null,
                        icon: const Icon(Icons.refresh))
                ]),
            body: SafeArea(
                child: Stack(fit: StackFit.expand, children: [
              Column(children: [
                if (message.isNotEmpty)
                  Container(
                      margin: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: .06),
                          borderRadius: AppTheme.radiusMdAll),
                      child: Row(children: [
                        Icon(
                            uncertain
                                ? Icons.pending_actions
                                : Icons.info_outline_rounded,
                            color: Theme.of(context).colorScheme.primary,
                            size: 20),
                        const SizedBox(width: 10),
                        Expanded(child: Text(message))
                      ])),
                Expanded(
                    child: AbsorbPointer(
                        absorbing: busy.isNotEmpty || (uncertain && !root),
                        child: ListView(
                            key: PageStorageKey((
                              step,
                              root ? null : list?.task.id,
                              step == _Step.preview ? drafts : null
                            )),
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
                            children: switch (step) {
                              _Step.tasks => _tasks(),
                              _Step.courses => _courses(list!),
                              _Step.ranking => _ranking(),
                              _Step.reorder => _reorderPage(),
                              _Step.preview => _review()
                            }))),
                if (action != null && busy.isEmpty)
                  Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                      child: SizedBox(width: double.infinity, child: action))
              ]),
              if (busy.isNotEmpty) _waiting(),
            ]))));
  }

  Widget _waiting() {
    final progress = writing && step == _Step.reorder && replaced > 0
        ? replaced / replacing
        : null;
    final card = AppCard(
        radius: AppTheme.radiusLg,
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox.square(
                  dimension: 38,
                  child: CircularProgressIndicator(
                      strokeWidth: 3.4, value: progress)),
              const SizedBox(height: 12),
              _WaitStatus(
                  key: ValueKey(operation), stage: busy, writing: writing),
              if (writing && (step == _Step.preview || step == _Step.reorder))
                TextButton(
                    onPressed: stop ? null : () => setState(() => stop = true),
                    child: Text(stop ? '正在停止' : '停止后续提交'))
            ])));
    return ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor.withValues(alpha: .90),
        child: Center(
            child: SingleChildScrollView(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 344),
                    child: card))));
  }
}

class _WaitStatus extends StatefulWidget {
  const _WaitStatus({super.key, required this.stage, required this.writing});
  final String stage;
  final bool writing;
  @override
  State<_WaitStatus> createState() => _WaitStatusState();
}

class _WaitStatusState extends State<_WaitStatus> {
  late final Timer timer;
  int seconds = 0;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => seconds = t.tick);
    });
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.writing
        ? '请勿重复提交'
        : seconds >= 3
            ? '玩命加载中....'
            : '加载中';
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(widget.stage,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Text('$text  ·  已用 $seconds 秒',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: context.textSecondary)),
          const SizedBox(height: 12),
          Text('学校网页加载较慢，请耐心等待。',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: context.textSecondary))
        ]));
  }
}

typedef _Drag = ({int group, int index});

class RankEditor extends StatefulWidget {
  const RankEditor({super.key, required this.plan, required this.changed});
  final RankPlan plan;
  final VoidCallback changed;

  @override
  State<RankEditor> createState() => _RankEditorState();
}

class _RankEditorState extends State<RankEditor> {
  RankPlan get plan => widget.plan;
  EdgeDraggingAutoScroller? scroller;
  bool dragging = false;
  @override
  void dispose() {
    scroller?.stopAutoScroll();
    super.dispose();
  }

  Widget _target(int group, int? index, Widget child) => DragTarget<_Drag>(
      onWillAcceptWithDetails: (details) {
        final d = details.data;
        if (group == d.group) return index != null && index != d.index;
        if (group == 0 || plan.capacity(group) == 0) return false;
        if (plan.allowRegrade) return true;
        if (plan.groups[d.group][d.index]['done']) return false;
        final rows = plan.groups[group];
        return rows.length < plan.capacity(group) ||
            (index == null
                ? rows.any((r) => !r['done'])
                : !rows[index]['done']);
      },
      onAcceptWithDetails: (details) {
        final d = details.data;
        if (plan.move(d.group, d.index, group, at: index)) {
          Haptics.tap();
          widget.changed();
        }
      },
      builder: (context, candidates, rejected) => ColoredBox(
          color: candidates.isEmpty
              ? rejected.isEmpty
                  ? Colors.transparent
                  : context.dangerColor.withValues(alpha: .07)
              : Theme.of(context).colorScheme.primary.withValues(alpha: .14),
          child: child));

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    String label(int i) => i == 0 ? '待分档' : plan.bands[i - 1]['name'];
    Widget row(int i, int j) {
      final item = plan.groups[i][j];
      final tile = ListTile(
          leading: const Icon(Icons.drag_indicator, size: 20),
          minLeadingWidth: 0,
          horizontalTitleGap: 5,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10),
          title: Text("${j + 1}. ${item['title']}"),
          subtitle: Text(item['teacher']),
          trailing: item['done'] &&
                  !plan.allowRegrade &&
                  plan.groups[i].length == 1
              ? const Icon(Icons.lock_outline)
              : PopupMenuButton<int>(
                  tooltip: '调整排名',
                  onSelected: (n) {
                    if (n < 0) {
                      plan.move(i, j, i, at: n == -1 ? j - 1 : j + 1);
                    } else if (!plan.move(i, j, n)) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('该档没有可调整的名额')));
                    }
                    widget.changed();
                  },
                  itemBuilder: (_) => [
                        if (j > 0)
                          const PopupMenuItem(value: -1, child: Text('向上移一位')),
                        if (j + 1 < plan.groups[i].length)
                          const PopupMenuItem(value: -2, child: Text('向下移一位')),
                        for (int n = 1; n < plan.groups.length; n++)
                          if (i != n && (!item['done'] || plan.allowRegrade))
                            PopupMenuItem(
                                value: n, child: Text('调至${label(n)}')),
                      ],
                  child: Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: 12, horizontal: 4),
                      child: Text('${label(i)} ▾'))));
      return _target(
          i,
          j,
          LongPressDraggable<_Drag>(
              data: (group: i, index: j),
              maxSimultaneousDrags: dragging ? 0 : 1,
              delay: const Duration(milliseconds: 240),
              hapticFeedbackOnStart: false,
              onDragStarted: () {
                setState(() => dragging = true);
                Haptics.tap();
                final parent = Scrollable.maybeOf(context);
                if (parent != null) {
                  scroller =
                      EdgeDraggingAutoScroller(parent, velocityScalar: 9);
                }
              },
              onDragUpdate: (d) => scroller?.startAutoScrollIfNecessary(
                  Rect.fromCenter(
                      center: d.globalPosition, width: 2, height: 140)),
              onDragEnd: (_) {
                scroller?.stopAutoScroll();
                scroller = null;
                if (mounted) setState(() => dragging = false);
              },
              dragAnchorStrategy: (_, ctx, position) =>
                  Offset(MediaQuery.sizeOf(ctx).width * .34, 72),
              feedback: Material(
                  color: context.cardColor,
                  elevation: 6,
                  borderRadius: AppTheme.radiusMdAll,
                  child: SizedBox(
                      width: MediaQuery.sizeOf(context).width * .68,
                      child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text("${item['title']} · ${item['teacher']}",
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: color))))),
              childWhenDragging: Opacity(opacity: .28, child: tile),
              child: tile));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (int i = 0; i < plan.groups.length; i++)
        if (i != 0 || plan.groups[i].isNotEmpty) ...[
          _target(
              i,
              null,
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                      i == 0
                          ? '待分档 · ${plan.groups.first.length} 门'
                          : '${label(i)} · ${plan.bands[i - 1]['range']} 分 · ${plan.groups[i].length}/${plan.capacity(i)} 门',
                      style: const TextStyle(fontWeight: FontWeight.bold)))),
          if (plan.groups[i].isNotEmpty)
            AppCard(
                radius: AppTheme.radiusMd,
                child: Column(children: [
                  for (int j = 0; j < plan.groups[i].length; j++) row(i, j)
                ])),
        ]
    ]);
  }
}

class _Review extends StatefulWidget {
  const _Review(this.draft, this.used, this.single);
  final CourseDraft draft;
  final Set<int> used;
  final bool single;
  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  late final input = TextEditingController(text: widget.draft.comment);
  late final choices = [...widget.draft.plan.indices];
  late final points = CourseDraft.points(widget.draft.form);
  String? error;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final original = d.original;
    final titles = d.form['titles'] as List;
    final range = scoreBand(d.row['band']);
    final count = choices.where((i) => i >= 0).length;
    var total = 0;
    for (final (i, choice) in choices.indexed) {
      if (choice >= 0) total += points[i][choice];
    }
    final issue = count != choices.length
        ? '还有 ${choices.length - count} 道题未选'
        : total < range.lower || total > range.upper
            ? '总分超出当前档位'
            : widget.used.contains(total)
                ? '与其他课程同分，请调整选项'
                : null;
    return EntryDialog(
        title: "${d.row['teacher']} · ${courseScore(total)} 分",
        action: widget.single ? '核对评价' : '保留草稿',
        pinActionAboveKeyboard: true,
        error: error,
        onSave: () {
          final text = input.text.trim();
          if (issue != null || text.isEmpty || text.length < d.form['min']) {
            setState(() => error = issue ?? '请按学校要求填写评语');
            return;
          }
          final plan = ScorePlan(total, choices);
          if (widget.single && original?.matches(plan, text) == true) {
            setState(() => error = '评价未改变，无需重复提交');
            return;
          }
          Navigator.pop(context,
              CourseDraft(d.row, d.form, plan, text, original: original));
        },
        children: [
          Text(d.row['title'],
              style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(
              '档位 ${courseScore(range.lower)}–${courseScore(range.upper)} 分 · 已选 $count/${choices.length}'),
          if (issue != null)
            Text(issue, style: TextStyle(color: context.dangerColor)),
          if (original != null) ...[
            const SizedBox(height: 8),
            Text('原分 ${courseScore(original.plan.total)} · 原评语'),
            Text(original.comment,
                style: TextStyle(color: context.textSecondary)),
            Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                    onPressed: () => setState(() {
                          choices.setAll(0, original.plan.indices);
                          input.text = original.comment;
                          error = null;
                        }),
                    child: const Text('恢复原答卷'))),
          ],
          const SizedBox(height: 8),
          for (int i = 0; i < titles.length; i++) ...[
            Text('${i + 1}. ${titles[i]}'),
            if (original != null && original.plan.indices[i] != choices[i])
              Text(
                  "原选项 · ${d.form['options'][i][original.plan.indices[i]]['label']}",
                  style: TextStyle(color: context.textSecondary)),
            DropdownButton<int>(
                isExpanded: true,
                value: choices[i] < 0 ? null : choices[i],
                hint: const Text('请选择'),
                items: [
                  for (int j = 0; j < points[i].length; j++)
                    DropdownMenuItem(
                        value: j,
                        child: Text(
                            "${d.form['options'][i][j]['label']} · ${courseScore(points[i][j])} 分",
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis))
                ],
                onChanged: (v) => setState(() {
                      if (v != null) choices[i] = v;
                      error = null;
                    })),
            const SizedBox(height: 8),
          ],
          Text(d.form['prompt']),
          TextField(
              controller: input,
              minLines: 2,
              maxLines: 5,
              maxLength: 2000,
              onChanged: (_) {
                if (error != null) setState(() => error = null);
              },
              decoration: EntryDialog.field(context,
                  d.form['min'] > 0 ? "评语至少 ${d.form['min']} 字" : '请填写评语')),
        ]);
  }
}
