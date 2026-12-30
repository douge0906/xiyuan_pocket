import 'dart:async';
import '../../services/storage_service.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/academic_term.dart';
import '../../models/course_model.dart';
import '../../models/credit_text.dart';
import '../../models/study_models.dart';
import '../../providers/user_config_provider.dart';
import '../../services/api_service.dart';
import '../../services/app_locale.dart';
import '../../services/campus/jwgl_client.dart';
import '../../services/course_storage.dart';
import '../../services/study_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/action_panel.dart';
import '../../widgets/app_card.dart';
import '../../widgets/campus_card_header.dart';
import '../../widgets/deer_art.dart';
import '../../widgets/local_result_search.dart';
import '../../widgets/loading_overlay.dart';
import '../../widgets/state_views.dart';

/// 我的学业 —— 把教务「学生学业情况查询」（`N105515`）搬进 App。
///
/// 一页五层（用户 2026-11-02 定的结构）：
///
/// ```
/// ┌ 顶栏      我的学业                          [刷新]
/// ├ 总览卡    GPA 3.62 · 计划135门 · 通过17门 · 在读15门
/// │           ━━━━━━━━░░░░░░  40 / 165 学分
/// ├ 状态筛选  全部 / 未过 / 在读 / 未修 / 已修
/// ├ 折叠板块  通识（必）       27门 通过14        🔴
/// │             · 每题：名称 / 性质·学分·学时 / 状态徽章
/// └ 页脚      数据来自教务 · <抓取时间>
/// ```
///
/// ## 三条设计取舍
///
/// 1. **总览数字全部照抄教务**，不自己算。教务页顶部就有「计划总课程 135 门
///    通过 17 门 未通过 0 门 未修 103 门 在读 15 门」，自己算必然和学校页面
///    对不上，用户一眼就发现。
/// 2. **课程行只给三样**：名称、`性质 · 学分 · 学时`、状态徽章。用户明确要求
///    「课程只标注重要信息」，成绩/绩点/建议学期都塞进点开的详情里。
/// 3. **拿不到培养方案就直说**。教务没给这一届配培养方案时显示
///    「教务暂未配置培养方案」，不伪造一份「未修」清单 —— 课表里没有的课，
///    我们根本不知道存不存在。
class MyStudyPage extends ConsumerStatefulWidget {
  const MyStudyPage({super.key});

  @override
  ConsumerState<MyStudyPage> createState() => _MyStudyPageState();
}

final studyApiProvider = Provider((ref) => ApiService.fetchStudy);

class _MyStudyPageState extends ConsumerState<MyStudyPage> {
  final _revision = StorageService.accountRevision.value;
  bool get _sameAccount => _revision == StorageService.accountRevision.value;
  bool _checking = true;
  bool _credentialBound = false;

  bool _loading = false;
  int _seconds = 0;
  Timer? _timer;

  StudyArchive? _archive;
  bool _fromCache = false;
  DateTime? _cacheUpdatedAt;
  String? _errorText;

  /// 教务未下发培养方案时，用本机课表课程做简易替代（离线兜底，非学业档案）。
  List<Course> _localCourses = [];

  /// 当前状态筛选。空集合 = 全部。
  Set<StudyState> _filter = {};

  /// 展开的板块 id。
  final Set<String> _expanded = <String>{};
  final _search = TextEditingController();
  final _listScroll = ScrollController();
  final _collapsedMatches = <String>{};

  void _resetFilters() {
    _search.clear();
    _filter = {};
    _collapsedMatches.clear();
  }

  /// 当前学年 / 学期（Mode B 查课表要用；`xqm` 3=第1学期、12=第2学期）
  String _xnm = '';
  String _xqm = '';

  @override
  void initState() {
    super.initState();
    // 学期码唯一真源见 models/academic_term.dart（1 月属秋季学期，不是春季）。
    final term = currentAcademicTerm();
    _xnm = term.xnm;
    _xqm = term.xqm;
    StorageService.accountRevision.addListener(_clearOwner);
    _bootstrap();
  }

  void _clearOwner() {
    _stopTimer();
    setState(() {
      _resetFilters();
      _archive = null;
      _localCourses = [];
      _errorText = null;
      _expanded.clear();
      _credentialBound = false;
      _checking = false;
      _loading = false;
    });
  }

  @override
  void dispose() {
    StorageService.accountRevision.removeListener(_clearOwner);
    _search.dispose();
    _listScroll.dispose();
    _timer?.cancel();
    super.dispose();
  }

  /// 首次进入：先读本机已绑定的账号 → 再读缓存 → 都没有就自动抓一次。
  ///
  /// 「自动抓一次」是有意的：进来一片空白、还要用户自己找右上角刷新，
  /// 是这轮刚统一掉的死路（考试页/教材页同规矩）。
  Future<void> _bootstrap() async {
    final config = await ref.read(userConfigProvider.notifier).ensureLoaded();
    if (!mounted || !_sameAccount) return;
    setState(() {
      _credentialBound = config.username.trim().isNotEmpty;
      _checking = false;
    });

    if (!_credentialBound) return;
    await _loadCache();
    if (!await StudyStore.isFresh() && mounted && _sameAccount && !_loading) {
      unawaited(_refresh(silent: true));
    }
  }

  Future<void> _loadCache() async {
    final cached = await StudyStore.load();
    if (cached == null) {
      // 无缓存：尝试用本机课表兜底展示。
      unawaited(_loadLocalCourses());
      return;
    }
    if (!mounted || !_sameAccount) return;
    final updatedAt = await StudyStore.loadUpdatedAt();
    if (!mounted || !_sameAccount) return;
    setState(() {
      _archive = cached;
      _fromCache = true;
      _cacheUpdatedAt = updatedAt;
      // 默认展开第一个板块：一进来就有内容，不用先点一下
      if (cached.blocks.isNotEmpty && _expanded.isEmpty) {
        _expanded.add(cached.blocks.first.id);
      }
    });
    if (cached.isUnconfigured) unawaited(_loadLocalCourses());
  }

  /// 读取本机已导入的课表，按课程名去重，作为「教务未下发」时的简易替代。
  ///
  /// 这只是课表视角的在读课程，不含培养方案/通过状态，UI 必须标注来源，
  /// 不能让用户误以为是完整学业档案。
  Future<void> _loadLocalCourses() async {
    final all = await CourseStorage.loadCourses();
    final seen = <String>{};
    final out = <Course>[];
    for (final c in all) {
      final key = c.name.trim();
      if (key.isEmpty || !seen.add(key)) continue;
      out.add(c);
    }
    if (!mounted || !_sameAccount) return;
    setState(() => _localCourses = out);
  }

  void _startTimer() {
    _seconds = 0;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _seconds++);
    });
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _refresh({bool silent = false}) async {
    // 🔴 重入保护：连点刷新会并发抓 10 个板块，后完成的旧结果会覆盖新的
    if (_loading || !_sameAccount) return;
    setState(() {
      _loading = true;
      _errorText = null;
    });
    _startTimer();

    try {
      final data = await ref.read(studyApiProvider)(xnm: _xnm, xqm: _xqm);
      final archive = data['data'] as StudyArchive;
      final saved = await StudyStore.save(archive, revision: _revision);
      if (!saved && _archive?.hasCourseDetails == true && !_archive!.partial) {
        if (mounted && _sameAccount) {
          setState(() => _errorText = S.tr('未取得完整档案，已保留上次记录'));
        }
        return;
      }
      if (!mounted || !_sameAccount) return;
      setState(() {
        if (_archive?.mode != archive.mode || !archive.hasCourseDetails) {
          _resetFilters();
        } else if (_filter.isNotEmpty && archive.filtered(_filter).isEmpty) {
          _filter = {};
        }
        _archive = archive;
        _expanded.retainAll(archive.blocks.map((b) => b.id));
        _collapsedMatches.clear();
        if (archive.partial) {
          _errorText = S.tr('部分板块未能刷新，请稍后重试');
        } else if (!archive.canCache) {
          _errorText = S.tr('教务暂未返回课程明细，请稍后重试');
        }
        _fromCache = false;
        _cacheUpdatedAt = null;
        if (archive.blocks.isNotEmpty &&
            !_expanded.contains(archive.blocks.first.id) &&
            _expanded.isEmpty) {
          _expanded.add(archive.blocks.first.id);
        }
      });
      if (archive.isUnconfigured) unawaited(_loadLocalCourses());
    } catch (e) {
      final msg = _humanize(e);
      if (!mounted || !_sameAccount) return;
      // 抓取失败但本机有缓存 → 继续展示缓存，不清空（本项目的铁律）
      if (_archive != null) {
        setState(() => _errorText = msg);
        // 顶部已有常驻提示，只有滚离页头后手动刷新才需要额外提醒。
        if (!silent && _listScroll.hasClients && _listScroll.offset > 24) {
          _toast(msg);
        }
      } else {
        setState(() => _errorText = msg);
        unawaited(_loadLocalCourses());
      }
    } finally {
      _stopTimer();
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 异常文案：`CampusException` 自带中文，其他异常去掉 `Exception: ` 前缀。
  String _humanize(Object e) {
    if (e is CampusException) return e.message;
    return e.toString().replaceFirst('Exception: ', '').trim();
  }

  void _toast(String msg) {
    if (!mounted || !_sameAccount) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final airy = context.tokens.isAiry;
    return StyledPageScaffold(
      safeBottom: true,
      appBar: AppBar(
        title: Text(S.tr('我的学业'),
            style: airy ? null : const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: airy ? null : context.styledBarColor,
        foregroundColor: airy ? null : context.actionColor,
        elevation: 0,
        actions: [
          IconButton(
            onPressed: _loading || !_credentialBound ? null : _refresh,
            tooltip: S.tr('重新获取学业数据'),
            icon: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _checking
          ? const LoadingState()
          : !_credentialBound
              ? _buildNeedLogin()
              : Stack(
                  children: [
                    Positioned.fill(child: _buildBody(isDark)),
                    if (_loading && _archive == null)
                      Positioned.fill(
                        child: LoadingOverlay(
                          seconds: _seconds,
                          message: S.tr('正在从教务系统读取学业数据，请稍候…'),
                        ),
                      ),
                  ],
                ),
    );
  }

  Widget _buildNeedLogin() {
    return EmptyState(
      message: S.tr('请先登录统一认证账号'),
      hint: S.tr('请到「我的」登录后查看教务培养方案'),
      artVariant: EmptyArtVariant.lock,
    );
  }

  static const _weekLabels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  /// 教务未下发培养方案时的本机课表兜底列表（仅在读课程，非完整学业档案）。
  Widget _buildLocalFallback(bool isDark) {
    String slotLabel(Course c) {
      final parts = <String>[];
      if (c.pattern == CoursePattern.fixed &&
          c.weekday >= 1 &&
          c.weekday <= 7) {
        parts.add(S.tr(_weekLabels[c.weekday - 1]));
      } else {
        parts.add(c.pattern.label);
      }
      parts.add(S.trArgs('第 {a}-{b} 节', {'a': c.startSlot, 'b': c.endSlot}));
      if (c.weeks.trim().isNotEmpty) parts.add(c.weeks.trim());
      return parts.join(' · ');
    }

    return ListView(
      controller: _listScroll,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        if (_errorText != null) ...[
          _buildErrorBanner(isDark, _errorText!),
          const SizedBox(height: 12),
        ],
        if (context.tokens.isAiry)
          AppCard(
            radius: AppTheme.radiusLg,
            clipBehavior: Clip.antiAlias,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CampusCardHeader(
                      scene: CampusScene.study,
                      actions: OutlinedButton.icon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: Text(S.tr('重新读取'))),
                      child: Text(S.tr('本机课表'),
                          style: TextStyle(
                              color: context.textPrimary,
                              fontSize: 20,
                              fontWeight: FontWeight.w700))),
                  Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      child: Text(
                          [
                            if (_archive?.isUnconfigured == true)
                              S.tr('教务暂未配置培养方案'),
                            S.tr('以下课程来自本机课表，无法据此判断学分和通过情况。'),
                          ].join('\n'),
                          style: TextStyle(
                              color: context.textSecondary,
                              fontSize: AppTheme.fontSmall,
                              height: 1.5))),
                ]),
          )
        else
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    S.tr(_archive?.isUnconfigured == true
                        ? '教务暂未配置培养方案'
                        : '仅显示本机课表'),
                    style: TextStyle(
                        fontSize: AppTheme.fontTitle,
                        fontWeight: FontWeight.w700,
                        color: context.textPrimary)),
                const SizedBox(height: 6),
                Text(
                  S.tr('以下为本机课表里的在读课程，仅供参考。'),
                  style: TextStyle(
                      fontSize: AppTheme.fontSmall,
                      color: context.textTertiary),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(S.tr('重新读取教务')),
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        for (final c in _localCourses)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: AppTheme.fontBody,
                        fontWeight: FontWeight.w600,
                        color: context.textPrimary)),
                const SizedBox(height: 4),
                Text(slotLabel(c),
                    style: TextStyle(
                        fontSize: AppTheme.fontSmall,
                        color: context.textTertiary)),
                if (c.teacher.trim().isNotEmpty ||
                    c.classroom.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      [c.teacher.trim(), c.classroom.trim()]
                          .where((s) => s.isNotEmpty)
                          .join(' · '),
                      style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          color: context.textTertiary),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildBody(bool isDark) {
    final archive = _archive;
    if (archive == null) {
      if (_errorText != null && _localCourses.isEmpty) {
        return ErrorState(message: _errorText!, onRetry: _refresh);
      }
      // 无学业数据但本机已有课表：用课表课程简易兜底。
      if (_localCourses.isNotEmpty) {
        return _buildLocalFallback(isDark);
      }
      return EmptyState(
        message: S.tr('还没有学业数据'),
        hint: S.tr('点右上角刷新，从教务系统读取一次'),
        artVariant: EmptyArtVariant.report,
      );
    }

    // 「教务暂未配置」是确定的结论，不是加载失败；但仍要给一个重试出口 ——
    // 学校随时可能补配培养方案，此前这里没有按钮，用户只能退出重进。
    if (archive.isUnconfigured && archive.blocks.isEmpty) {
      // 26 级等教务未下发培养方案时，用本机课表课程做简易替代，而不是只给空状态。
      if (_localCourses.isNotEmpty) {
        return _buildLocalFallback(isDark);
      }
      return EmptyState(
        message: S.tr('教务暂未配置培养方案'),
        hint: [
          if (archive.notice.isNotEmpty &&
              archive.notice != kUnconfiguredNotice)
            archive.notice,
          if (_errorText != null) _errorText!,
          S.tr('学校配置完成后，可在这里重新读取。')
        ].join('\n'),
        artVariant: EmptyArtVariant.report,
        action: OutlinedButton.icon(
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: Text(S.tr('重新读取')),
        ),
      );
    }

    final airy = context.tokens.isAiry;
    final keyword = airy ? _search.text.trim() : '';
    final filtering = _filter.isNotEmpty || keyword.isNotEmpty;
    final blocks = archive.filtered(_filter, keyword: keyword);
    final originals = {for (final block in archive.blocks) block.id: block};
    final matched = blocks.fold<int>(0, (n, b) => n + b.courseCount);

    return ListView(
      controller: _listScroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        if (_errorText != null) ...[
          _buildErrorBanner(isDark, _errorText!),
          const SizedBox(height: 12),
        ],
        if (airy) _airyOverview(archive) else _buildOverview(archive, isDark),
        const SizedBox(height: 14),
        if (airy && archive.hasCourseDetails) ...[
          LocalResultSearch(
              controller: _search,
              hint: archive.totalCourses != null &&
                      archive.totalCourses != archive.allCourses.length
                  ? S.trArgs(
                      '在 {n} 门明细中搜课名或课号', {'n': archive.allCourses.length})
                  : S.tr('搜课程名或课程号'),
              onChanged: () => setState(_collapsedMatches.clear)),
          const SizedBox(height: 6),
        ],
        if (archive.hasCourseDetails) _buildFilters(archive, isDark),
        if (filtering && airy)
          Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                    liveRegion: true,
                    child: Text(
                        matched == 0
                            ? S.tr('当前筛选下没有课程')
                            : S.trArgs('匹配 {n} / {all} 门', {
                                'n': matched,
                                'all': archive.allCourses.length
                              }),
                        style: TextStyle(
                            fontSize: AppTheme.fontSmall,
                            color: context.textSecondary))),
                TextButton(
                    onPressed: () => setState(_resetFilters),
                    child: Text(S.tr('重置筛选'))),
              ])
        else
          const SizedBox(height: 10),
        if (blocks.isEmpty && !airy)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: EmptyState(
              message: S.tr('当前筛选下没有课程'),
              hint: S.tr('换一个状态看看，或点「全部」'),
              artVariant: EmptyArtVariant.search,
            ),
          )
        else
          for (final b in blocks) ...[
            // 板块统计只取原始数据，筛选结果只决定下面显示哪些课。
            _buildBlock(filtering ? originals[b.id]! : b, isDark,
                matches: filtering ? b.courses : null),
            const SizedBox(height: 10),
          ],
        const SizedBox(height: 8),
        _buildFooter(archive),
      ],
    );
  }

  // ==================== ① 总览卡 ====================

  Widget _airyOverview(StudyArchive a) {
    final t = context.tokens;
    final timetable = a.mode == StudyMode.degraded;
    final creditLine = timetable ? null : _creditLine(a);
    final at = a.fetchedAt ?? _cacheUpdatedAt;
    // 总览使用教务返回的字段。未返回、部分返回或仅有课表时不补零。
    final stats = <(String, int)>[
      if (!timetable && a.totalCourses != null) (S.tr('计划'), a.totalCourses!),
      if (!timetable && a.passedCourses != null) (S.tr('通过'), a.passedCourses!),
      if (!timetable && a.studyingCourses != null)
        (S.tr('在读'), a.studyingCourses!),
    ];
    return AppCard(
      radius: AppTheme.radiusLg,
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CampusCardHeader(
          scene: CampusScene.study,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(S.tr(timetable ? '仅课表' : '学业总览'),
                style: TextStyle(
                    fontSize: AppTheme.fontBody,
                    color: t.inkSecondary,
                    fontWeight: FontWeight.w600)),
            if (!timetable && a.gpa != null) ...[
              const SizedBox(height: 3),
              FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(TextSpan(
                    text: a.gpa!.toStringAsFixed(2),
                    style: TextStyle(
                        fontSize: AppTheme.fontHero,
                        color: t.heroInk,
                        fontWeight: FontWeight.w800,
                        height: 1.1),
                    children: [
                      TextSpan(
                          text: '  GPA',
                          style: TextStyle(
                              fontSize: AppTheme.fontSmall,
                              fontWeight: FontWeight.w600,
                              color: t.inkSecondary))
                    ],
                  ))),
            ],
            const SizedBox(height: 6),
            Text(
                [
                  if (_fromCache) S.tr('本地缓存'),
                  if (at != null) _fmtTime(at),
                  if (!_fromCache && at == null) S.tr('教务系统')
                ].join(' · '),
                style: TextStyle(
                    fontSize: AppTheme.fontCaption, color: t.inkSecondary)),
          ]),
        ),
        if (a.major.isNotEmpty ||
            stats.isNotEmpty ||
            creditLine != null ||
            timetable)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (a.major.isNotEmpty)
                Text(a.major,
                    style: TextStyle(
                        fontSize: AppTheme.fontBody,
                        fontWeight: FontWeight.w600,
                        color: t.ink)),
              if (timetable) ...[
                const SizedBox(height: 6),
                Text(S.tr('教务暂未配置培养方案，修读状态由课表推导。'),
                    style: TextStyle(
                        color: t.inkSecondary, fontSize: AppTheme.fontSmall)),
              ],
              if (stats.isNotEmpty) ...[
                if (a.major.isNotEmpty) const SizedBox(height: 10),
                Wrap(spacing: 22, runSpacing: 6, children: [
                  for (final (label, count) in stats)
                    Text.rich(TextSpan(
                      text: '$label  ',
                      style: TextStyle(
                          color: t.inkSecondary, fontSize: AppTheme.fontSmall),
                      children: [
                        TextSpan(
                            text: '$count',
                            style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: t.ink))
                      ],
                    )),
                ]),
              ],
              if (creditLine != null) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: _creditProgress(a),
                  minHeight: 6,
                  color: t.accent,
                  backgroundColor: t.accentWash,
                  borderRadius: BorderRadius.circular(6),
                  semanticsLabel: creditLine,
                ),
                const SizedBox(height: 7),
                Text(creditLine,
                    style: TextStyle(
                        color: t.inkSecondary, fontSize: AppTheme.fontSmall)),
              ],
            ]),
          ),
      ]),
    );
  }

  Widget _buildOverview(StudyArchive a, bool isDark) {
    final creditText = _creditLine(a);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              if (a.gpa != null)
                Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        a.gpa!.toStringAsFixed(2),
                        style: TextStyle(
                          fontSize: 30,
                          height: 1.0,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.5,
                          color: context.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text('GPA',
                            style: TextStyle(
                                fontSize: AppTheme.fontCaption,
                                height: 1.0,
                                color: context.textTertiary)),
                      ),
                    ]),
              if (a.totalCourses != null)
                _metric(S.tr('计划'), '${a.totalCourses}${S.tr('门')}'),
              if (a.passedCourses != null)
                _metric(S.tr('通过'), '${a.passedCourses}${S.tr('门')}'),
              if (a.studyingCourses != null)
                _metric(S.tr('在读'), '${a.studyingCourses}${S.tr('门')}'),
            ],
          ),
          if (a.major.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    a.major,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: AppTheme.fontSmall,
                        color: context.textSecondary),
                  ),
                ),
                if (a.mode == StudyMode.degraded)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppTheme.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(S.tr('仅课表'),
                        style: const TextStyle(
                            fontSize: 10, color: Color(0xFFB45309))),
                  ),
              ],
            ),
          ],
          if (creditText != null) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: _creditProgress(a),
                minHeight: 5,
                backgroundColor: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : const Color(0xFFF1F3F5),
                valueColor: AlwaysStoppedAnimation<Color>(
                    context.actionColor.withValues(alpha: 0.55)),
              ),
            ),
            const SizedBox(height: 6),
            Text(creditText,
                style: TextStyle(
                    fontSize: AppTheme.fontSmall, color: context.textTertiary)),
          ],
        ],
      ),
    );
  }

  Widget _metric(String label, String value) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(value,
            style: TextStyle(
                fontSize: AppTheme.fontBody,
                fontWeight: FontWeight.w600,
                color: context.textPrimary)),
        const SizedBox(width: 3),
        Text(label,
            style: TextStyle(
                fontSize: AppTheme.fontCaption, color: context.textTertiary)),
      ],
    );
  }

  /// `已获 40 / 要求 165 学分`。两个值都得有才显示 —— 只有一个时算不出进度，
  /// 显示出来只会让人以为「还差 0 分」。
  String? _creditLine(StudyArchive a) {
    final got = a.earnedCredits;
    final need = a.requiredCredits;
    if (got == null || need == null || need <= 0) return null;
    return S.trArgs('已获 {got} / 要求 {need} 学分',
        {'got': creditText(got), 'need': creditText(need)});
  }

  double _creditProgress(StudyArchive a) {
    final got = a.earnedCredits;
    final need = a.requiredCredits;
    if (got == null || need == null || need <= 0) return 0;
    return (got / need).clamp(0.0, 1.0);
  }

  // ==================== ② 状态筛选 ====================

  Widget _buildFilters(StudyArchive a, bool isDark) {
    final counts = a.stateCounts;
    final items = <(Set<StudyState>, String, int)>[
      (const <StudyState>{}, '全部', a.allCourses.length),
      if ((counts[StudyState.failed] ?? 0) > 0)
        ({StudyState.failed}, '未过', counts[StudyState.failed]!),
      ({StudyState.studying}, '在读', counts[StudyState.studying] ?? 0),
      if (a.isFull)
        ({StudyState.notStarted}, '未修', counts[StudyState.notStarted] ?? 0),
      if (a.isFull || (counts[StudyState.passed] ?? 0) > 0)
        ({StudyState.passed}, '已修', counts[StudyState.passed] ?? 0),
      if ((counts[StudyState.replaced] ?? 0) > 0)
        ({StudyState.replaced}, '替代', counts[StudyState.replaced] ?? 0),
    ];
    final t = context.tokens;
    final chips = [
      for (final (states, label, count) in items)
        ChoiceChip(
          label: Text(count > 0 ? '${S.tr(label)} $count' : S.tr(label)),
          labelStyle: TextStyle(
            fontSize: AppTheme.fontSmall,
            fontWeight: t.isAiry ? FontWeight.w600 : null,
            color: t.isAiry
                ? (_setEquals(_filter, states) ? t.actionInk : t.inkSecondary)
                : null,
          ),
          selectedColor: t.isAiry ? t.accentWash : null,
          selected: _setEquals(_filter, states),
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          onSelected: (_) => setState(() {
            _filter = states;
            _collapsedMatches.clear();
          }),
        )
    ];
    // 英文大字下六个状态占满四行，保留横向滚动让首门课能露出。
    if (t.isAiry &&
        (AppLocale.current != AppLanguage.en ||
            MediaQuery.sizeOf(context).width >= 400)) {
      return Wrap(spacing: 6, runSpacing: 2, children: chips);
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (final chip in chips)
          Padding(padding: const EdgeInsets.only(right: 6), child: chip)
      ]),
    );
  }

  static bool _setEquals(Set<StudyState> a, Set<StudyState> b) =>
      a.length == b.length && a.every(b.contains);

  // ==================== ③ 折叠板块 ====================

  Widget _buildBlock(StudyBlock b, bool isDark, {List<StudyCourse>? matches}) {
    final t = context.tokens;
    final filtering = matches != null;
    final rows = matches ?? b.courses;
    final open = filtering
        ? !_collapsedMatches.contains(b.id)
        : _expanded.contains(b.id);
    final timetable = _archive?.mode == StudyMode.degraded;
    final label = filtering
        ? S.trArgs('匹配 {n} / {all} 门', {'n': rows.length, 'all': b.courseCount})
        : timetable
            ? S.trArgs('共 {n} 门课', {'n': b.courseCount})
            : '${b.courseCount}${S.tr('门')} · ${S.tr('通过')} ${b.passedCount}';
    final stacked = AppLocale.current == AppLanguage.en ||
        MediaQuery.textScalerOf(context).scale(AppTheme.fontBody) > 18;
    final count = Text(label,
        style: TextStyle(
            fontSize: AppTheme.fontSmall,
            color:
                filtering && t.isAiry ? t.actionInk : context.textSecondary));
    final content = Column(
      children: [
        InkWell(
          onTap: () => setState(() {
            if (filtering) {
              if (open) {
                _collapsedMatches.add(b.id);
              } else {
                _collapsedMatches.remove(b.id);
              }
            } else if (open) {
              _expanded.remove(b.id);
            } else {
              _expanded.add(b.id);
            }
          }),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                if (!timetable && !filtering) ...[
                  _statusDot(b),
                  const SizedBox(width: 8)
                ],
                Expanded(
                    child: Text(b.name,
                        style: TextStyle(
                            fontSize: AppTheme.fontBody,
                            fontWeight: FontWeight.w600,
                            color: context.textPrimary))),
                if (!stacked) ...[const SizedBox(width: 6), count],
                const SizedBox(width: 2),
                AnimatedRotation(
                    turns: open ? .5 : 0,
                    duration: const Duration(milliseconds: 160),
                    child: Icon(Icons.keyboard_arrow_down_rounded,
                        size: 20, color: context.textTertiary)),
              ]),
              if (stacked) ...[const SizedBox(height: 4), count],
              if (open && !timetable) ...[
                const SizedBox(height: 8),
                if (filtering)
                  Text(
                      S.trArgs('整个板块通过 {pass} / {total} 门',
                          {'pass': b.passedCount, 'total': b.courseCount}),
                      style: TextStyle(
                          color: context.textSecondary,
                          fontSize: AppTheme.fontSmall))
                else
                  _buildBlockStats(b, isDark),
              ],
            ]),
          ),
        ),
        if (open && rows.isNotEmpty)
          Container(
            width: double.infinity,
            color: t.isAiry
                ? t.surface
                : isDark
                    ? Colors.white.withValues(alpha: .02)
                    : const Color(0xFFFAFBFC),
            child: Column(
                children: [for (final c in rows) _buildCourseRow(c, isDark)]),
          ),
      ],
    );
    if (t.isAiry) {
      return AppCard(
          radius: AppTheme.radiusLg,
          clipBehavior: Clip.antiAlias,
          child: content);
    }
    return Container(
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: context.borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }

  /// 状态点：未过 → 红；有未达标 → 黄；全通过 → 绿；空板块 → 灰。
  Widget _statusDot(StudyBlock b) {
    late final Color color;
    if (b.courses.isEmpty) {
      color = context.textTertiary.withValues(alpha: 0.5);
    } else if (b.courses.any((c) => c.state == StudyState.failed)) {
      color = AppTheme.danger;
    } else if (!b.isComplete) {
      color = AppTheme.warning;
    } else {
      color = AppTheme.success;
    }
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }

  /// 展开后的统计行。**只显示有值的** —— 教务对子板块的「要求学分」一律给 `1.0`
  /// （实测 10 个子节点全是这个怪值），显示出来只会让人以为「这板块只要 1 学分」。
  Widget _buildBlockStats(StudyBlock b, bool isDark) {
    final hasEarned = b.earnedCredits != null && b.earnedCredits! > 0;
    final parts = <String>[
      if (b.courses.isNotEmpty || !hasEarned)
        S.trArgs('学分合计 {c}', {'c': creditText(b.courseCredits)})
    ];
    if (hasEarned) {
      parts.add(S.trArgs('已获 {c}', {'c': creditText(b.earnedCredits!)}));
    }
    if (b.courses.any((c) => c.state == StudyState.studying)) {
      final n = b.courses.where((c) => c.state == StudyState.studying).length;
      parts.add(S.trArgs('在读 {n}', {'n': n}));
    }
    if (b.courses.any((c) => c.state == StudyState.failed)) {
      final n = b.courses.where((c) => c.state == StudyState.failed).length;
      parts.add(S.trArgs('未过 {n}', {'n': n}));
    }
    // 2026-11-30：百分比改成向下取整，并且只有真的 100% 才写 100。
    // `round()` 有两处会说谎：2/3 = 66.7% 被写成 67%（多算了），
    // 199/200 = 99.5% 被写成 100% —— 明明还有一门没过，进度却说「完成 100%」。
    // 学业进度宁可少说一点，也不能说「完成了」。
    final rawProgress = b.progress.clamp(0.0, 1.0);
    final pct = rawProgress >= 1 ? 100 : (rawProgress * 100).floor();
    if (b.courses.isEmpty) {
      return Text(
        hasEarned
            ? S.trArgs('已获 {c}', {'c': creditText(b.earnedCredits!)})
            : S.tr('教务暂未返回该板块的课程明细'),
        style: TextStyle(
            fontSize: AppTheme.fontSmall, color: context.textSecondary),
      );
    }
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 8,
      runSpacing: 5,
      children: [
        Text(
          parts.join(' · '),
          style: TextStyle(
              fontSize: AppTheme.fontSmall, color: context.textSecondary),
        ),
        Text(S.trArgs('完成 {p}%', {'p': pct}),
            style: TextStyle(
                fontSize: AppTheme.fontCaption, color: context.textTertiary)),
      ],
    );
  }

  // ==================== ④ 课程行 ====================

  Widget _buildCourseRow(StudyCourse c, bool isDark) {
    return InkWell(
      onTap: () => _showCourseDetail(c),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: context.borderColor.withValues(alpha: 0.5),
              width: 0.6,
            ),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.name,
                    maxLines: context.tokens.isAiry ? 3 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppTheme.fontBody,
                      height: 1.3,
                      color: context.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    AppLocale.current == AppLanguage.zh
                        ? c.subtitleLine
                        : [
                            if (c.nature.isNotEmpty) c.nature,
                            S.trArgs('{c} 学分', {'c': creditText(c.credits)}),
                            if (c.hours.isNotEmpty) c.hours,
                          ].join(' · '),
                    maxLines: context.tokens.isAiry ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: AppTheme.fontSmall,
                        height: 1.3,
                        color: context.textTertiary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * .32),
                child: _stateBadge(c.state)),
          ],
        ),
      ),
    );
  }

  Widget _stateBadge(StudyState s) {
    final t = context.tokens;
    late final Color color;
    switch (s) {
      case StudyState.failed:
        color = t.isAiry ? t.danger : AppTheme.danger;
        break;
      case StudyState.studying:
        color = context.actionColor;
        break;
      case StudyState.notStarted:
        color = context.textTertiary;
        break;
      case StudyState.passed:
        color = t.isAiry ? t.success : AppTheme.success;
        break;
      case StudyState.replaced:
        color = t.isAiry ? t.actionInk : const Color(0xFF8B5CF6);
        break;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        S.tr(s.label),
        style: TextStyle(
            fontSize: AppTheme.fontCaption,
            height: 1.1,
            color: color,
            fontWeight: FontWeight.w500),
      ),
    );
  }

  /// 课程详情：**居中 Dialog**（R8：禁底部弹窗），右上角 ×。
  void _showCourseDetail(StudyCourse c) {
    showDialog<void>(
      context: context,
      builder: (ctx) => ValueListenableBuilder(
        valueListenable: StorageService.accountRevision,
        builder: (context, revision, _) => ActionPanel(
          title: S.tr('课程详情'),
          child: revision != _revision
              ? Text(S.tr('账号已切换，请重新打开页面'))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(c.name,
                        style: TextStyle(
                            fontSize: AppTheme.fontTitle,
                            height: 1.35,
                            fontWeight: FontWeight.w600,
                            color: context.textPrimary)),
                    const SizedBox(height: 10),
                    _detailRow(
                        context,
                        S.tr('修读状态'),
                        S.tr(c.state.label) +
                            (c.stateFromServer ? '' : S.tr('（客户端推导）'))),
                    if (c.courseNo.isNotEmpty)
                      _detailRow(context, S.tr('课程号'), c.courseNo),
                    _detailRow(context, S.tr('课程性质'),
                        c.nature.isEmpty ? '—' : c.nature),
                    _detailRow(context, S.tr('课程类别'),
                        c.category.isEmpty ? '—' : c.category),
                    _detailRow(context, S.tr('学分'), creditText(c.credits)),
                    if (c.hours.isNotEmpty)
                      _detailRow(context, S.tr('学时'), c.hours),
                    if (c.studyYear.isNotEmpty || c.studyTerm.isNotEmpty)
                      _detailRow(
                          context,
                          S.tr('修读学期'),
                          [c.studyYear, c.studyTerm]
                              .where((e) => e.isNotEmpty)
                              .join(' ')),
                    if (c.suggestYear.isNotEmpty || c.suggestTerm.isNotEmpty)
                      _detailRow(
                          context,
                          S.tr('建议学期'),
                          [c.suggestYear, c.suggestTerm]
                              .where((e) => e.isNotEmpty)
                              .join(' ')),
                    if (c.hasScore) ...[
                      const SizedBox(height: 4),
                      Container(height: 0.6, color: context.borderColor),
                      const SizedBox(height: 4),
                      if (c.score.isNotEmpty)
                        _detailRow(context, S.tr('成绩'), c.score),
                      if (c.maxScore.isNotEmpty && c.maxScore != c.score)
                        _detailRow(context, S.tr('最高成绩'), c.maxScore),
                      if (c.gpa.isNotEmpty)
                        _detailRow(context, S.tr('绩点'), c.gpa),
                    ],
                  ],
                ),
        ),
      ),
    );
  }

  // 从弹窗自身订阅字号变化，系统切换大字时无需关闭并重开。
  static Widget _detailRow(BuildContext context, String label, String value) {
    final size = MediaQuery.textScalerOf(context).scale(AppTheme.fontSmall);
    final english = AppLocale.current == AppLanguage.en;
    if ((english && size > 16) || size > 23) {
      return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    color: context.textSecondary)),
            Text(value,
                style: TextStyle(
                    fontSize: AppTheme.fontBody, color: context.textPrimary)),
          ]));
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: english ? 114 : (size * 4 + 12).clamp(68.0, 108.0),
            child: Text(label,
                style: TextStyle(
                    fontSize: AppTheme.fontSmall, color: context.textTertiary)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  height: 1.4,
                  color: context.textPrimary),
            ),
          ),
        ],
      ),
    );
  }

  // ==================== ⑤ 错误条 / 页脚 ====================

  Widget _buildErrorBanner(bool isDark, String msg) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: AppTheme.danger.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_rounded, size: 18, color: Color(0xFFEF4444)),
          const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                _fromCache && _archive?.hasCourseDetails == true
                    ? S.trArgs('{msg}\n下面是上次成功获取的数据。', {'msg': msg})
                    : msg,
                style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    height: 1.5,
                    color: context.textPrimary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(StudyArchive a) {
    final at = a.fetchedAt ?? _cacheUpdatedAt;
    final parts = <String>[S.tr('数据来自正方教务系统')];
    if (!context.tokens.isAiry && a.mode == StudyMode.degraded) {
      parts.add(S.tr('教务暂未配置培养方案，按课程类别分组'));
    }
    if (a.notice.isNotEmpty && a.mode != StudyMode.degraded) {
      parts.add(a.notice);
    }
    if (!context.tokens.isAiry) {
      if (at != null) parts.add(S.trArgs('更新于 {t}', {'t': _fmtTime(at)}));
      if (_fromCache) parts.add(S.tr('本地缓存'));
    }

    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        parts.join(' · '),
        textAlign: TextAlign.center,
        style: TextStyle(
            fontSize: AppTheme.fontCaption,
            height: 1.7,
            color: context.textTertiary),
      ),
    );
  }

  static String _fmtTime(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.month}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }
}
