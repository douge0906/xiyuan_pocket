import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/app_locale.dart';
import '../../services/chaoxing/chaoxing_sync_service.dart';
import '../../widgets/empty_state_art.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/app_card.dart';

import '../../widgets/state_views.dart';
import '../../widgets/learning_actions.dart';

/// 学习通同步。
///
/// 布局取舍（2026-11-24 用户反馈「重构布局减少用户登录占比、极力去除小字
/// 提示、只保留关键信息、加入作业/考试两个列表」）：
///
/// * **没绑定时整页只有一张卡**：两行输入 + 一个按钮。原来的「可能遇到」
///   三条 bullet 收进右下角一个「登录不上？」入口，用户不点就看不见。
/// * **绑定后页面主体是两个列表**（作业 / 考试），状态与操作收成一条顶栏，
///   「自动同步」「解除绑定」进右上角菜单 —— 设置项不该占首屏。
/// * 列表数据来自本地缓存（`works()`/`exams()`），进页面立刻有内容；
///   同步成功后再刷新一次。**不为了「有数据」去等网络**。
class ChaoxingSyncPage extends StatefulWidget {
  const ChaoxingSyncPage({super.key});

  @override
  State<ChaoxingSyncPage> createState() => _ChaoxingSyncPageState();
}

class _ChaoxingSyncPageState extends State<ChaoxingSyncPage> {
  final TextEditingController _accountCtl = TextEditingController();
  final TextEditingController _pwdCtl = TextEditingController();

  bool _loading = true;
  bool _busy = false;
  bool _bound = false;
  bool _enabled = true;
  bool _pendingOnly = true;
  Timer? _expiry;

  void _scheduleExpiry() {
    _expiry?.cancel();
    final now = DateTime.now();
    final times = [
      DateTime(now.year, now.month, now.day + 1),
      for (final row in _works)
        if (row.isTodo && row.deadline != null && row.deadline!.isAfter(now))
          row.deadline!,
    ]..sort();
    _expiry = Timer(times.first.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _scheduleExpiry();
    });
  }

  int _generation = 0;
  bool _obscure = true;
  bool _showHints = false;
  String _account = '';
  String _summary = '';
  String? _error;
  DateTime? _lastSync;

  List<CxTaskRow> _works = const [];
  List<CxTaskRow> _exams = const [];

  @override
  void initState() {
    super.initState();
    ChaoxingSyncService.revision.addListener(_load);
    unawaited(_load());
  }

  @override
  void dispose() {
    _expiry?.cancel();
    ChaoxingSyncService.revision.removeListener(_load);
    _accountCtl.dispose();
    _pwdCtl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_generation;
    await ChaoxingSyncService.prepareLocal();
    final bound = await ChaoxingSyncService.isBound();
    final account = await ChaoxingSyncService.account();
    final enabled = await ChaoxingSyncService.enabled();
    final last = await ChaoxingSyncService.lastSyncAt();
    final summary = await ChaoxingSyncService.lastSummary();
    final works = await ChaoxingSyncService.works();
    final exams = await ChaoxingSyncService.exams();
    if (!mounted || request != _generation) return;
    setState(() {
      _bound = bound;
      _account = account;
      _enabled = enabled;
      _lastSync = last;
      _summary = summary;
      _works = works;
      _exams = exams;
      _loading = false;
    });
    _scheduleExpiry();
  }

  Future<void> _bind() async {
    final account = _accountCtl.text.trim();
    final password = _pwdCtl.text;
    if (account.isEmpty || password.isEmpty) {
      setState(() => _error = S.tr('账号和密码都要填'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ChaoxingSyncService.bind(account, password);
      if (!mounted) return;
      if (!r.ok) {
        setState(() => _error = r.message);
        return;
      }
      _pwdCtl.clear();
      await _load();
      if (!mounted) return;
      _toast(r.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _syncNow() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ChaoxingSyncService.syncNow();
      if (!mounted) return;
      if (r.error != null) {
        setState(() => _error = r.error);
        _toast(S.trArgs('同步失败：{err}', {'err': r.error}));
        return;
      }
      _toast(r.summary);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unbind() async {
    if (_busy) return;
    final ok = await _confirm(
      title: S.tr('解除绑定'),
      body: S.tr('清除本机学习通登录信息和列表缓存，保留已导入的待办和考试。'),
      confirmText: S.tr('解除'),
      danger: true,
    );
    if (ok != true) return;
    await ChaoxingSyncService.unbind();
    if (!mounted) return;
    _accountCtl.clear();
    _pwdCtl.clear();
    await _load();
    if (!mounted) return;
    _toast(S.tr('已解除绑定'));
  }

  Future<void> _toggleEnabled(bool v) async {
    setState(() => _enabled = v);
    await ChaoxingSyncService.setEnabled(v);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<bool?> _confirm({
    required String title,
    required String body,
    required String confirmText,
    bool danger = false,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          side: BorderSide(color: ctx.borderColor),
        ),
        titlePadding: const EdgeInsets.fromLTRB(20, 18, 8, 0),
        title: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: AppTheme.fontHeading,
                  fontWeight: FontWeight.w600,
                  color: ctx.textPrimary,
                ),
              ),
            ),
            IconButton(
              tooltip: S.tr('关闭'),
              icon:
                  Icon(Icons.close_rounded, size: 20, color: ctx.textTertiary),
              onPressed: () => Navigator.of(ctx).pop(false),
            ),
          ],
        ),
        contentPadding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
        content: Text(
          body,
          style: TextStyle(
            fontSize: AppTheme.fontBody,
            height: 1.5,
            color: ctx.textSecondary,
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(12, 4, 16, 10),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(S.tr('取消'),
                style: TextStyle(
                    fontSize: AppTheme.fontBody, color: ctx.textSecondary)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: danger ? ctx.dangerColor : AppTheme.primaryColor,
              minimumSize: const Size(0, 40),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmText,
                style: const TextStyle(
                    fontSize: AppTheme.fontBody, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  // ───────────────── 构建 ─────────────────

  @override
  Widget build(BuildContext context) {
    return StyledPageScaffold(
      appBar: AppBar(
        title: Text(
          S.tr('学习通同步'),
          style: const TextStyle(
            fontSize: AppTheme.fontHeading,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          if (_bound)
            IconButton(
              tooltip: S.tr('立即同步'),
              onPressed: _busy ? null : _syncNow,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded, size: 20),
            ),
          if (_bound)
            PopupMenuButton<int>(
              tooltip: S.tr('更多'),
              icon: const Icon(Icons.more_vert_rounded, size: 20),
              onSelected: (v) {
                if (v == 0) _toggleEnabled(!_enabled);
                if (v == 1) unawaited(_unbind());
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 0,
                  child: Row(
                    children: [
                      Icon(
                        _enabled
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                        size: 18,
                        color: context.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Text(S.tr('自动同步'), style: const TextStyle(fontSize: 14)),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 1,
                  child: Row(
                    children: [
                      Icon(Icons.link_off_rounded,
                          size: 18, color: context.dangerColor),
                      const SizedBox(width: 8),
                      Text(S.tr('解除绑定'),
                          style: TextStyle(
                              fontSize: 14, color: context.dangerColor)),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
      body: Column(children: [
        ValueListenableBuilder(
          valueListenable: ChaoxingSyncService.progress,
          builder: (context, progress, child) {
            if (progress == null) return const SizedBox.shrink();
            return LinearProgressIndicator(
              value:
                  progress.total == 0 ? null : progress.done / progress.total,
              minHeight: 3,
            );
          },
        ),
        Expanded(
            child: _loading
                ? const LoadingState()
                : (_bound ? _buildBound() : _buildBind())),
      ]),
    );
  }

  // ───────────────── 未绑定：一行说明 + 两行输入 ─────────────────

  Widget _buildBind() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        AppCard(
          radius: AppTheme.radiusLg,
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.end,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.sync_rounded,
                          size: 18, color: context.actionColor),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          S.tr('绑定学习通账号'),
                          style: TextStyle(
                            fontSize: AppTheme.fontTitle,
                            fontWeight: FontWeight.w600,
                            color: context.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  TextButton(
                    onPressed: () => setState(() => _showHints = !_showHints),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      _showHints ? S.tr('收起') : S.tr('登录不上？'),
                      style: TextStyle(
                        fontSize: AppTheme.fontSmall,
                        color: context.textTertiary,
                      ),
                    ),
                  ),
                ],
              ),
              if (_showHints) ...[
                const SizedBox(height: 8),
                _hint(S.tr('要人机验证或短信验证时，先用手机 App 登录一次学习通再回来。')),
                _hint(S.tr('连着输错密码会被临时锁定，等一会儿再试。')),
                _hint(S.tr('依赖学习通私有接口，它改版后可能同步不到。')),
              ],
              const SizedBox(height: 14),
              TextField(
                controller: _accountCtl,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  hintText: S.tr('学习通账号（手机号）'),
                  isDense: true,
                  prefixIcon:
                      const Icon(Icons.person_outline_rounded, size: 18),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd)),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _pwdCtl,
                obscureText: _obscure,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _bind(),
                decoration: InputDecoration(
                  hintText: S.tr('学习通密码'),
                  isDense: true,
                  prefixIcon: const Icon(Icons.lock_outline_rounded, size: 18),
                  suffixIcon: IconButton(
                    tooltip: _obscure ? S.tr('显示密码') : S.tr('隐藏密码'),
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 18,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd)),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                _errorBox(_error!),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primaryColor,
                    foregroundColor: AppTheme.onPrimaryColor,
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    ),
                  ),
                  onPressed: _busy ? null : _bind,
                  child: _busy
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppTheme.onPrimaryColor,
                          ),
                        )
                      : Text(
                          S.tr('登录并同步'),
                          style: const TextStyle(
                            fontSize: AppTheme.fontBody,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _hint(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(
          text,
          style: TextStyle(
            fontSize: AppTheme.fontSmall,
            height: 1.4,
            color: context.textTertiary,
          ),
        ),
      );

  // ───────────────── 已绑定：顶栏 + 两个列表 ─────────────────

  Widget _buildBound() {
    final works = _works.where((row) => row.isTodo).length;
    final exams = _exams.where((row) => row.isTodo).length;
    final header = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(children: [
        Expanded(
          child: Tooltip(
            message: [
              if (_account.length > 6)
                '${_account.substring(0, 3)}••••${_account.substring(_account.length - 3)}',
              _summary,
            ].join(' · '),
            child: Text(
                _lastSync == null
                    ? S.tr('尚未同步')
                    : '${_fmtDateTime(_lastSync!)} ${S.tr("已同步")}',
                style: TextStyle(
                    color: context.textSecondary,
                    fontSize: AppTheme.fontSmall)),
          ),
        ),
        const SizedBox(width: 8),
        FilterChip(
          label: Text(S.tr('只看待处理')),
          selected: _pendingOnly,
          selectedColor: context.textPrimary.withValues(alpha: .08),
          checkmarkColor: context.textPrimary,
          labelStyle: TextStyle(
              color: context.textPrimary, fontSize: AppTheme.fontSmall),
          side: BorderSide.none,
          onSelected: (value) => setState(() => _pendingOnly = value),
        ),
      ]),
    );
    final errLine = _error == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: _errorBox(_error!),
          );

    final summaryLine = !_summary.startsWith('部分')
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              _summary,
              style: TextStyle(
                fontSize: AppTheme.fontSmall,
                color: context.textSecondary,
              ),
            ),
          );

    return DefaultTabController(
      length: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          errLine,
          summaryLine,
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: context.textPrimary,
            unselectedLabelColor: context.textTertiary,
            indicatorColor: context.textPrimary,
            indicatorSize: TabBarIndicatorSize.label,
            labelStyle: const TextStyle(
                fontSize: AppTheme.fontBody, fontWeight: FontWeight.w600),
            unselectedLabelStyle: const TextStyle(fontSize: AppTheme.fontBody),
            tabs: [
              Tab(
                  text: S.trArgs(
                      '作业 {n}', {'n': _pendingOnly ? works : _works.length})),
              Tab(
                  text: S.trArgs(
                      '考试 {n}', {'n': _pendingOnly ? exams : _exams.length})),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _taskList(_works, variant: EmptyArtVariant.todo,
                    empty: S.tr(_pendingOnly ? '没有待处理的作业' : '暂无作业')),
                _taskList(_exams, variant: EmptyArtVariant.calendar,
                    empty: S.tr(_pendingOnly ? '没有待处理的考试' : '没有考试')),
              ],
            ),
          ),
          if (_works.any((row) => row.todo != null))
            SafeArea(
              top: false,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(children: [
                  Icon(Icons.info_outline,
                      size: 17, color: context.textSecondary),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(S.tr('勾选仅在本机完成，不会提交作业。关闭筛选可撤销。'),
                          style: TextStyle(
                              fontSize: AppTheme.fontCaption,
                              color: context.textSecondary))),
                ]),
              ),
            ),
        ],
      ),
    );
  }

  Widget _taskList(List<CxTaskRow> rows,
      {required EmptyArtVariant variant, required String empty}) {
    if (_pendingOnly) rows = rows.where((row) => row.isTodo).toList();
    if (rows.isEmpty) {
      return RefreshIndicator(
        onRefresh: _syncNow,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: AppEmptyState(
                  variant: variant, title: empty, compact: true),
            ),
          ],
        ),
      );
    }
    final sorted = [...rows]..sort((a, b) {
        final r = a.sortRank.compareTo(b.sortRank);
        if (r != 0) return r;
        final ad = a.deadline, bd = b.deadline;
        if (ad == null && bd == null) return 0;
        if (ad == null) return 1;
        if (bd == null) return -1;
        return ad.compareTo(bd);
      });
    return RefreshIndicator(
      onRefresh: _syncNow,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        itemCount: sorted.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, i) => _taskRow(sorted[i]),
      ),
    );
  }

  Widget _taskRow(CxTaskRow row) {
    final overdue =
        row.isOverdue || row.status == ChaoxingSyncService.cxOverdue;
    final done = row.isGraded || row.isSubmitted || row.locallyDone;
    final todo = row.todo;
    final actionable = todo != null && (row.locallyDone || row.isTodo);
    final deadline = row.deadline;
    final imminent = row.isTodo &&
        !row.isExam &&
        DateUtils.isSameDay(deadline, DateTime.now());
    final dueText = deadline == null
        ? S.tr(row.isExam ? '未提供开考时间' : '未提供截止时间')
        : '${_fmtDateTime(deadline)} ${S.tr(row.isExam ? "开考" : "截止")}';
    final dueColor = overdue
        ? context.dangerColor
        : imminent
            ? context.warningColor
            : context.textSecondary;
    return AppCard(
      radius: AppTheme.radiusLg,
      bordered: true,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (actionable)
          IconButton(
            tooltip: S.tr(done ? '撤销本机完成' : '标记本机完成'),
            color: done ? context.textPrimary : context.textSecondary,
            icon: Icon(done
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked),
            onPressed: _busy
                ? null
                : () => runLearningAction(
                    context,
                    () =>
                        LearningPlan.setCompleted(todo, !done, DateTime.now())),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 12, 12, 0),
            child: Icon(
                row.isExam
                    ? Icons.event_note_outlined
                    : Icons.assignment_outlined,
                color: context.textSecondary),
          ),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(row.title,
                    style: TextStyle(
                        fontSize: AppTheme.fontBody,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: done || overdue
                            ? context.textSecondary
                            : context.textPrimary))),
            PopupMenuButton<String>(
              tooltip: S.tr('更多'),
              enabled: !_busy,
              icon: const Icon(Icons.more_horiz_rounded),
              onSelected: (_) => confirmLearningRemoval(
                  context, row.title, () => LearningPlan.remove(row)),
              itemBuilder: (_) => [
                PopupMenuItem(
                    value: 'remove',
                    child: Text(S.tr('永久移除'),
                        style: TextStyle(color: context.dangerColor))),
              ],
            ),
          ]),
          if (row.courseName.trim().isNotEmpty || !row.isTodo)
            Text(
                [row.courseName.trim(), if (!row.isTodo) S.tr(row.statusLabel)]
                    .where((part) => part.isNotEmpty)
                    .join(' · '),
                style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    color: context.textSecondary)),
          const SizedBox(height: 8),
          Row(children: [
            Icon(Icons.calendar_today_outlined, size: 16, color: dueColor),
            const SizedBox(width: 8),
            Expanded(
                child: Text(dueText,
                    style: TextStyle(
                        fontSize: AppTheme.fontSmall,
                        color: dueColor,
                        fontWeight: FontWeight.w500))),
          ]),
          if (actionable && !done) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Material(
                color: context.textPrimary.withValues(alpha: .055),
                borderRadius: AppTheme.radiusMdAll,
                child: InkWell(
                  borderRadius: AppTheme.radiusMdAll,
                  onTap: _busy ? null : () => editLearningRange(context, todo),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 11),
                    child: Row(children: [
                      const Icon(Icons.notifications_none_rounded, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(learningRange(todo),
                              style: const TextStyle(
                                  fontSize: AppTheme.fontSmall))),
                      const Icon(Icons.edit_outlined, size: 17),
                    ]),
                  ),
                ),
              ),
            ),
          ],
        ])),
      ]),
    );
  }

  Widget _errorBox(String msg) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: context.dangerColor.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        border: Border.all(color: context.dangerColor.withValues(alpha: .35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded,
              size: 16, color: context.dangerColor),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              msg,
              style: TextStyle(
                fontSize: AppTheme.fontSmall,
                height: 1.4,
                color: context.dangerColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _fmtDateTime(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final now = DateTime.now();
    final sameDay =
        d.year == now.year && d.month == now.month && d.day == now.day;
    if (sameDay) {
      return S.trArgs('今天 {t}', {'t': '${two(d.hour)}:${two(d.minute)}'});
    }
    return '${d.month}/${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }
}
