import '../../services/storage_service.dart';
import '../../services/daily_updates.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import '../../widgets/empty_state_art.dart';
import '../../widgets/state_views.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/api_service.dart';
import '../../services/app_locale.dart';
import '../../providers/user_config_provider.dart';
import '../../models/credit_text.dart';
import '../../models/grade_stats.dart';
import '../../providers/grade_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/loading_overlay.dart';
import '../../widgets/site_links.dart';
import '../../widgets/app_card.dart';
import '../../widgets/campus_card_header.dart';
import '../../widgets/deer_art.dart';
import '../../widgets/semester_picker.dart';

/// 成绩查询（v2.4.5 起与「考试安排」彻底分开，各自独立页面）。
///
/// - 不再要求输入账密：直接使用「用户页已绑定的统一认证账号」，
///   由客户端去教务系统抓取。
/// - 推送链接 likewise 借用已绑定的推送链接，页面不再暴露该输入项。
/// - 界面刻意保持清爽：只有「账号一行 + 一个大按钮 + 结果」，不使用小字说明。
class GradeQueryPage extends ConsumerStatefulWidget {
  const GradeQueryPage({super.key});

  @override
  ConsumerState<GradeQueryPage> createState() => _GradeQueryPageState();
}

class _GradeQueryPageState extends ConsumerState<GradeQueryPage> {
  bool _checking = true;
  bool _loadingCache = true;
  bool _credentialBound = false;

  bool _querying = false;
  int _seconds = 0;
  Timer? _timer;

  String? _message;

  /// 已展开的学期（key = 学期名）。默认只显示 3 门课（2026-11-30）。
  final Set<String> _expandedSems = <String>{};

  /// 是否展开「全部 / 选修」细账（2026-11-04 用户 m19892 #3）。
  ///
  /// 默认关：评奖评优只看必修，先把必修的那两个数摆出来；
  /// 想核对总和与选修时点一下展开。
  bool _showAllStats = false;

  /// 当前选中的学期（2026-11-04 用户 m19892 #1）。
  ///
  /// 空串 = 全部学期。用户原话：「成绩页面选择器 建议把这一块修改为
  /// 按时间排序 类似待办里的滚动选择器 如 26-27-1 / 25-26-2 / 25-26-1」。
  /// 默认仍是「全部学期」，不改变 m19335 #1「一次列完所有成绩」的口径。
  String _semesterFilter = '';

  /// 当前学期课程筛选 / 排序
  final TextEditingController _search = TextEditingController();
  String _keyword = '';

  /// 本地缓存的成绩数据里的学期列表
  List<dynamic> _semesters = [];

  /// 缓存的保存时间（ISO8601），用于显示「数据新鲜度」。
  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  /// 首次进入：先读本地缓存；**没有缓存时自动查一次** ——
  /// 查询按钮已收到右上角（刷新），不留「进去一片空白、不知道要点哪」的死路。
  Future<void> _bootstrap() async {
    await _load();
    await _loadCachedSemesters();
    if (mounted && _credentialBound && _semesters.isEmpty && !_querying) {
      unawaited(_query());
    }
  }

  Future<void> _loadCachedSemesters() async {
    // 成绩缓存来自 gradeProvider（唯一数据源）
    final cached = await ref.read(gradeProvider.notifier).ensureLoaded();
    if (!mounted) return;
    final list = cached.semesters;
    if (!mounted) return;
    setState(() {
      _loadingCache = false;
      if (list.isEmpty) return;
      _semesters = list;
      // 2026-11-04（m19335 #1）：不再有「选中的学期」，所有学期在本页平铺。
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    // 配置来自 userConfigProvider（唯一数据源）
    final config = await ref.read(userConfigProvider.notifier).ensureLoaded();
    if (!mounted) return;
    setState(() {
      _checking = false;
      // 本地版「绑定」的语义 = 本地已填写统一认证账号
      _credentialBound = config.username.trim().isNotEmpty;
    });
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

  Future<void> _query() async {
    if (_querying) return;
    setState(() {
      _querying = true;
      _message = null;
    });
    _startTimer();

    try {
      // 不传账密：用本机已保存的凭证
      final owner = await StorageService.gradeOwner();
      if (owner == null) return;
      final r = await ApiService.pushGrades();
      if (owner != await StorageService.gradeOwner() || !mounted) return;
      final semesters = (r['semesters'] as List<dynamic>?) ?? [];
      final partial = r['partial'] == true;
      if (semesters.isNotEmpty && !partial) {
        await ref.read(gradeProvider.notifier).save(
              expectedOwner: owner,
              semesters: semesters,
              summary: r['summary'] as Map<String, dynamic>?,
              student: r['student'] as Map<String, dynamic>?,
            );
      }
      if (owner != await StorageService.gradeOwner() || !mounted) return;
      setState(() {
        // 成功不弹绿色横幅；只有部分学期抓取失败时给出可重试提示。
        _message = partial ? S.tr('部分学期查询失败，当前结果可能不完整，请重试') : null;
        if (semesters.isNotEmpty && (!partial || _semesters.isEmpty)) {
          _semesters = semesters;
        }
      });
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '').trim();
      if (!mounted) return;
      setState(() {
        _message = msg.isEmpty ? S.tr('查询失败，请稍后重试') : msg;
      });
    } finally {
      _stopTimer();
      if (mounted) setState(() => _querying = false);
    }
  }

  Future<void> _openExternal(String url) async {
    try {
      // 跳系统浏览器：内嵌 WebView 打开官网会错位、遮挡，体验差。
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) _toast(S.trArgs('打开失败：{e}', {'e': '$e'}));
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return StyledPageScaffold(
      safeBottom: true,
      appBar: AppBar(
        title: Text(S.tr('成绩查询'),
            style: TextStyle(
                fontSize: t.isAiry ? AppTheme.fontHeading : null,
                fontWeight: FontWeight.bold)),
        backgroundColor: t.isAiry ? t.canvas : context.styledBarColor,
        foregroundColor: t.isAiry ? t.ink : context.actionColor,
        scrolledUnderElevation: t.isAiry ? 0 : null,
        elevation: 0, // 2026-10-13：原 0.5 会在顶部多一道浅阴影，与全局 appBarTheme（0）不一致
        // 右上角只留刷新。
        //
        // 2026-11-04（m19335 #1）：用户明确「成绩总览指的单纯是所有搜索框加所有成绩，
        // 不是什么总览页面」→ 删掉独立的总览页入口（`GradeOverviewPage`），
        // 改成**本页把所有学期的成绩平铺在一起**，上方一个搜索框统管全部。
        actions: [
          IconButton(
            onPressed: _querying ? null : _query,
            tooltip: S.tr('刷新成绩'),
            icon: _querying
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: (_checking || _loadingCache)
          ? const LoadingState()
          : Stack(
              children: [
                Positioned.fill(
                  child: RefreshIndicator(
                    onRefresh: _query,
                    child: ListView(
                      padding: t.isAiry
                          ? const EdgeInsets.fromLTRB(16, 8, 16, 32)
                          : const EdgeInsets.fromLTRB(20, 16, 20, 32),
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        // 2026-11-04（m19335 #1）：学期选择器撤掉 ——
                        // 所有学期的成绩都在本页平铺，不需要先选一个。
                        _buildOverview(),
                        const SizedBox(height: 16),
                        _buildResult(),
                        const SizedBox(height: 20),
                        SiteLinksRow(onOpen: _openExternal),
                      ],
                    ),
                  ),
                ),
                if (_querying)
                  Positioned.fill(child: LoadingOverlay(seconds: _seconds)),
              ],
            ),
    );
  }

  /// 总览卡。
  ///
  /// 🔴 2026-11-04（用户 m19892 #3）：**主显必修，选修收进折叠区**。
  ///    用户原话：「我校评奖评优等只看必修课成绩，选修课成绩是不计入的，
  ///    即『60=100』，建议右上角的绩点优先显示『必修课绩点』和
  ///    『必修课加权平均成绩』，选修课可以隐藏，点一下进去可以看总和和选修」。
  ///    所以这张卡的默认视图只回答一件事：**必修课打成了什么样**。
  Widget _buildOverview() {
    final state = ref.watch(gradeProvider);
    final summary = state.summary;
    if (summary.isEmpty && _semesters.isEmpty) return const SizedBox.shrink();

    final all = _allCourses();
    final reqList = all.where((c) => kindOfCourse(c) == CourseKind.required);
    final eleList = all.where((c) => kindOfCourse(c) == CourseKind.elective);
    final unkList = all.where((c) => kindOfCourse(c) == CourseKind.unknown);

    final req = CourseStats.from(reqList);
    final ele = CourseStats.from(eleList);
    final every = CourseStats.from(all);

    // 教务没回 `kcxzmc` 的学校（或老缓存）里必修会是空的。
    // 这时总览与学期小结都明确标出「全部」。
    final main = req.isEmpty ? every : req;
    final mainIsRequired = !req.isEmpty;
    final mainTag = mainIsRequired ? S.tr('必修') : S.tr('全部');

    final name = (state.student['xm'] ?? '').toString().trim();
    final time = DateTime.tryParse(state.savedAt);
    // 英文标签较长，窄屏时让两项指标各占半行，避免单词在中间截断。
    final airy = context.tokens.isAiry;
    final separateToggle = (airy && _compactFilters) ||
        (AppLocale.current == AppLanguage.en &&
            MediaQuery.sizeOf(context).width < 480) ||
        MediaQuery.textScalerOf(context).scale(AppTheme.fontSmall) > 18;
    return AppCard(
      radius: AppTheme.radiusLg,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CampusCardHeader(
            scene: CampusScene.grades,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (airy &&
                    (_semesterFilter.isNotEmpty || _keyword.trim().isNotEmpty))
                  Text(S.tr('统计全部学期'),
                      style: TextStyle(
                          color: context.tokens.actionInk,
                          fontSize: AppTheme.fontSmall,
                          fontWeight: FontWeight.w600)),
                Row(children: [
                  Flexible(
                      child: Text(S.trArgs('{tag}课绩点', {'tag': mainTag}),
                          style: TextStyle(
                              fontSize: AppTheme.fontBody,
                              fontWeight: FontWeight.w600,
                              color: context.textSecondary))),
                  IconButton(
                    onPressed: _showGpaInfo,
                    tooltip: S.tr('绩点口径'),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.info_outline_rounded,
                        size: 17, color: context.textSecondary),
                  ),
                ]),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(TextSpan(
                    text: main.isEmpty ? '—' : main.gpa.toStringAsFixed(2),
                    style: TextStyle(
                        fontSize: AppTheme.fontHero,
                        height: 1.1,
                        fontWeight: FontWeight.w800,
                        color: context.textPrimary),
                    children: [
                      TextSpan(
                          text: ' / 5.0',
                          style: TextStyle(
                              fontSize: AppTheme.fontBody,
                              fontWeight: FontWeight.w500,
                              color: context.textSecondary)),
                    ],
                  )),
                ),
                if (name.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          color: context.textPrimary)),
                ],
                if (time != null) ...[
                  const SizedBox(height: 3),
                  Text(S.trArgs('上次同步 {time}', {'time': updateTime(time)}),
                      style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          color: context.textSecondary)),
                ],
                const SizedBox(height: 6),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 11, 12, 12),
            child: Column(children: [
              Row(children: [
                _metric(S.trArgs('{tag}加权', {'tag': mainTag}), main.avgText),
                if (airy)
                  Container(
                      width: 1,
                      height: 28,
                      margin: const EdgeInsets.symmetric(horizontal: 12),
                      color: context.tokens.hairline),
                _metric(S.trArgs('{tag}学分', {'tag': mainTag}),
                    main.isEmpty ? '—' : creditText(main.credits)),
                if (!every.isEmpty && !separateToggle)
                  Expanded(
                      flex: _compactFilters ? 3 : 2, child: _statsToggle()),
              ]),
              if (!every.isEmpty && separateToggle) _statsToggle(),
              if (_showAllStats && !every.isEmpty) ...[
                const SizedBox(height: 10),
                Divider(height: 1, color: context.borderColor),
                const SizedBox(height: 10),
                _statLine(S.tr('全部'), every),
                const SizedBox(height: 6),
                _statLine(S.tr('选修'), ele),
                if (unkList.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  _statLine(S.tr('未标注性质'), CourseStats.from(unkList)),
                ],
              ],
            ]),
          ),
        ],
      ),
    );
  }

  Widget _statsToggle() => InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        onTap: () => setState(() => _showAllStats = !_showAllStats),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            Flexible(
                child: Text(_showAllStats ? S.tr('收起') : S.tr('全部 / 选修'),
                    textAlign: TextAlign.end,
                    style: TextStyle(
                        fontSize: AppTheme.fontSmall,
                        fontWeight: FontWeight.w600,
                        color: context.actionColor))),
            Icon(
                _showAllStats
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                size: 18,
                color: context.actionColor),
          ]),
        ),
      );

  Widget _statLine(String tag, CourseStats s) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 66,
          child: Text(tag,
              style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  fontWeight: FontWeight.w600,
                  color: context.textPrimary)),
        ),
        Expanded(
          child: Text(
            s.isEmpty
                ? S.tr('暂无')
                : S.trArgs('绩点 {g} · 加权 {a} · {c} 学分 · {n} 门', {
                    'g': s.gpa.toStringAsFixed(2),
                    'a': s.avgText,
                    'c': creditText(s.credits),
                    'n': s.count,
                  }),
            style: TextStyle(
                fontSize: AppTheme.fontSmall, color: context.textSecondary),
          ),
        ),
      ],
    );
  }

  List<Map<String, dynamic>> _allCourses() {
    final out = <Map<String, dynamic>>[];
    for (final s in _semesters) {
      if (s is! Map) continue;
      out.addAll(_semesterCourses(Map<String, dynamic>.from(s)));
    }
    return out;
  }

  Widget _metric(String label, String value) => Expanded(
      flex: 2,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label,
            style: TextStyle(
                fontSize: AppTheme.fontSmall, color: context.textSecondary)),
        const SizedBox(height: 2),
        FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value,
                style: TextStyle(
                    fontSize: AppTheme.fontHeading,
                    fontWeight: FontWeight.w700,
                    color: context.textPrimary))),
      ]));

  /// 所有学期的成绩平铺在一起，上方一个搜索框 + 排序统管全部。
  ///
  /// 2026-11-04（m19335 #1）：用户原话「成绩总览指的单纯是所有搜索框加所有成绩，
  /// 不是什么总览页面」→ 删掉独立的总览页与学期选择器，本页一次列完所有学期。
  Widget _buildResult() {
    if (!_credentialBound && _semesters.isEmpty) {
      return _needLogin();
    }
    final sections = <Map<String, dynamic>>[];
    for (final s in _semesters) {
      if (s is! Map) continue;
      final map = Map<String, dynamic>.from(s);
      if (_semesterCourses(map).isEmpty) continue;
      sections.add(map);
    }
    if (_message == null && sections.isEmpty) {
      return _emptyState(Icons.assignment_outlined, S.tr('还没有查询结果，下拉或点右上角刷新'));
    }

    // 按学期名倒序 = 时间从新到旧（2026-11-04 用户 m19892 #1 的「按时间排序」）。
    sections.sort((a, b) => '${b['name']}'.compareTo('${a['name']}'));

    // 选了某个学期就只留那一段；`_semesterFilter` 为空串表示全部。
    final shown = _semesterFilter.isEmpty
        ? sections
        : sections
            .where((s) => _shortSemName('${s['name']}') == _semesterFilter)
            .toList();

    final hits = <MapEntry<Map<String, dynamic>, List<Map<String, dynamic>>>>[];
    var total = 0;
    for (final sem in shown) {
      final courses = _visibleCourses(_semesterCourses(sem));
      total += courses.length;
      if (courses.isNotEmpty) hits.add(MapEntry(sem, courses));
    }

    final airy = context.tokens.isAiry;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_message != null) _errorCard(),
        // 2026-11-04（用户 m20455 #5）：学期选择器「明显化」+ 搜索框压缩，
        // 两者并排一行。原来选择器是左对齐的一行小字、搜索框单独占整块卡片，
        // 视觉重心全在搜索上，用户找不到切换学期的地方。
        if (sections.isNotEmpty)
          if (airy && _compactFilters) ...[
            _buildSemesterSelector(sections),
            const SizedBox(height: 8),
            _buildSearchField(),
          ] else
            Row(
              children: [
                if (airy)
                  Flexible(flex: 4, child: _buildSemesterSelector(sections))
                else
                  Flexible(child: _buildSemesterSelector(sections)),
                const SizedBox(width: 8),
                Expanded(flex: airy ? 5 : 1, child: _buildSearchField()),
              ],
            ),
        if (sections.isNotEmpty && !airy) const SizedBox(height: 10),
        if (sections.isEmpty)
          _emptyState(Icons.school_outlined, S.tr('暂无成绩数据'))
        else if (total == 0)
          _emptyState(Icons.search_off_rounded, S.tr('没有匹配的课程'))
        else
          for (final hit in hits) _buildSemesterSection(hit.key, hit.value),
      ],
    );
  }

  bool get _compactFilters =>
      MediaQuery.sizeOf(context).width < 360 ||
      MediaQuery.textScalerOf(context).scale(AppTheme.fontSmall) > 15;

  /// 窄屏优先显示当前学期，点开后仍通过 [showSemesterPicker] 选择。
  Widget _buildSemesterSelector(List<Map<String, dynamic>> sections) {
    final t = context.tokens;
    final label = _semesterFilter.isEmpty ? S.tr('全部学期') : _semesterFilter;
    final count = _semesterFilter.isEmpty
        ? sections.length
        : sections
            .where((s) => _shortSemName('${s['name']}') == _semesterFilter)
            .length;
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius:
              BorderRadius.circular(t.isAiry ? t.radiusMd : AppTheme.radiusSm),
          onTap: sections.isEmpty ? null : () => _pickSemesterFilter(sections),
          child: Container(
            // 2026-11-30：加一圈 1px 描边，让它一眼是「可以点的筛选器」，
            // 而不是一行带下划箭头的文字。
            constraints: t.isAiry ? const BoxConstraints(minHeight: 48) : null,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: t.isAiry && _semesterFilter.isNotEmpty
                  ? t.accentWash
                  : context.surfaceColor,
              borderRadius: BorderRadius.circular(
                  t.isAiry ? t.radiusMd : AppTheme.radiusSm),
              border: t.isAiry ? null : Border.all(color: context.borderColor),
            ),
            child: Row(
              mainAxisSize: t.isAiry ? MainAxisSize.max : MainAxisSize.min,
              children: [
                if (!_compactFilters || t.isAiry) ...[
                  Icon(Icons.event_note_rounded,
                      size: t.isAiry ? 18 : 15,
                      color: t.isAiry ? t.actionInk : context.textTertiary),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  fit: t.isAiry ? FlexFit.tight : FlexFit.loose,
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          fontWeight: FontWeight.w600,
                          color: context.textPrimary)),
                ),
                const SizedBox(width: 4),
                if (t.isAiry ? _semesterFilter.isEmpty : !_compactFilters)
                  Text('($count)',
                      style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          color: context.textTertiary)),
                Icon(Icons.expand_more_rounded,
                    size: 17, color: context.textTertiary),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickSemesterFilter(List<Map<String, dynamic>> sections) async {
    final labels = <String>[
      S.tr('全部学期'),
      ...sections.map((s) => _shortSemName('${s['name']}'))
    ];
    final current = _semesterFilter.isEmpty
        ? 0
        : labels.indexOf(_semesterFilter).clamp(0, labels.length - 1);
    final picked = await showSemesterPicker(
      context,
      labels: labels,
      currentIndex: current,
      title: S.tr('选择学期'),
    );
    if (picked == null || !mounted) return;
    setState(() => _semesterFilter = picked == 0 ? '' : labels[picked]);
  }

  Widget _needLogin() {
    return AppCard(
      radius: AppTheme.radiusMd,
      bordered: true,
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          EmptyArt(
              variant: EmptyArtVariant.lock,
              size: 76,
              color: context.actionColor),
          const SizedBox(height: 8),
          Text(S.tr('还没有绑定统一认证账号'),
              style: TextStyle(
                  fontSize: AppTheme.fontBody,
                  fontWeight: FontWeight.w600,
                  color: context.textPrimary)),
          const SizedBox(height: 4),
          Text(S.tr('请先在「我的」绑定账号，再回来刷新成绩'),
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  height: 1.4,
                  color: context.textTertiary)),
        ],
      ),
    );
  }

  Widget _errorCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: context.dangerColor.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded,
              size: 20, color: context.dangerColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _message!,
              style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  height: 1.5,
                  color: context.textPrimary),
            ),
          ),
          TextButton(
            onPressed: _querying ? null : _query,
            child: Text(S.tr('重试'),
                style: const TextStyle(fontSize: AppTheme.fontSmall)),
          ),
        ],
      ),
    );
  }

  /// 一个学期的成绩段：学期名 + 学分绩点小结 + 该学期命中的课程卡。
  ///
  /// 版式沿用「掌上徐工」口味：小字小结放上面，课程卡逐条往下。
  /// 搜索框已提到 `_buildResult` 顶部统管全部学期，这里不再重复渲染。
  Widget _buildSemesterSection(
      Map<String, dynamic> sem, List<Map<String, dynamic>> visible) {
    final courses = _semesterCourses(sem);
    final all = courses.length;
    final t = context.tokens;
    final filtering = t.isAiry && _keyword.trim().isNotEmpty;
    final name = (sem['name'] ?? '').toString();
    final muted = context.textSecondary;

    // 2026-11-04（用户 m19892 #3）：学期小结也走必修口径，与顶部总览一致。
    // 原来这里读的是教务给的 `total_xf` / `gpa`（含选修），
    // 于是「总览说必修绩点 3.6、这一行说 3.4」，用户没法对账。
    final reqOnly =
        courses.where((c) => kindOfCourse(c) == CourseKind.required).toList();
    final eleOnly =
        courses.where((c) => kindOfCourse(c) == CourseKind.elective).toList();
    final stats = CourseStats.from(reqOnly.isEmpty ? courses : reqOnly);
    // 没有必修记录时回退「全部」，与总览一致要明说，不能悄悄把选修算进来。
    final reqTag = reqOnly.isEmpty ? S.tr('全部') : S.tr('必修');
    final onlyElectives =
        courses.isNotEmpty && eleOnly.length == courses.length;
    final summaryText = [
      if (filtering) S.tr('整个学期'),
      S.trArgs(
          '{tag}绩点 {g}', {'tag': reqTag, 'g': stats.gpa.toStringAsFixed(2)}),
      S.trArgs('{tag}加权 {a}', {'tag': reqTag, 'a': stats.avgText}),
      S.trArgs('{c} 学分', {'c': creditText(stats.credits)}),
      if (reqOnly.isNotEmpty && eleOnly.isNotEmpty)
        S.trArgs('另有选修 {n} 门', {'n': eleOnly.length}),
      if (onlyElectives)
        S.trArgs('仅选修 {n} 门', {'n': eleOnly.length})
      else if (reqOnly.isEmpty)
        S.tr('未区分必修'),
    ].join(' · ');

    // 2026-11-30（用户要求）：每个学期整体套一个 1px 描边的盒子，
    // 默认只露 3 门，其余折叠成「展开全部」——一学期十几门会把页面拉得很长。
    final expanded = _expandedSems.contains(name);
    final shown =
        expanded || visible.length <= 3 ? visible : visible.sublist(0, 3);
    final hiddenCount = visible.length - shown.length;

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: t.isAiry
          ? const EdgeInsets.fromLTRB(14, 6, 14, 5)
          : const EdgeInsets.fromLTRB(10, 4, 10, 10),
      decoration: BoxDecoration(
        // 学期分组内已有课程卡，非经典风格让底层纹理透出，不叠加第二层玻璃。
        color: context.designStyle.isClassic
            ? context.surfaceColor
            : context.surfaceColor.withValues(alpha: .42),
        borderRadius:
            BorderRadius.circular(t.isAiry ? t.radiusLg : AppTheme.radiusMd),
        border: t.isAiry ? null : Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 8, 2, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    name.isEmpty ? S.tr('未知学期') : _shortSemName(name),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppTheme.fontBody,
                      fontWeight: FontWeight.w700,
                      color: context.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (filtering)
                  Expanded(
                    child: Text(
                      S.trArgs('匹配 {n} / {all} 门',
                          {'n': visible.length, 'all': all}),
                      textAlign: TextAlign.end,
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall, color: t.actionInk),
                    ),
                  )
                else
                  Text(S.trArgs('{n} 门', {'n': all}),
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          color: context.textTertiary)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
            child: Text(
              summaryText,
              style: TextStyle(
                  fontSize: AppTheme.fontSmall, height: 1.35, color: muted),
            ),
          ),
          for (final c in shown) ...[
            if (t.isAiry) Divider(height: 1, color: t.hairline),
            _buildCourseTile(c),
          ],
          if (hiddenCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: TextButton(
                onPressed: () => setState(() => _expandedSems.add(name)),
                style: TextButton.styleFrom(
                  minimumSize: Size(0, context.tokens.isAiry ? 44 : 34),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(S.trArgs('展开全部（还有 {n} 门）', {'n': hiddenCount}),
                    style: const TextStyle(fontSize: AppTheme.fontSmall)),
              ),
            )
          else if (expanded && visible.length > 3)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: TextButton(
                onPressed: () => setState(() => _expandedSems.remove(name)),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(S.tr('收起'),
                    style: const TextStyle(fontSize: AppTheme.fontSmall)),
              ),
            ),
        ],
      ),
    );
  }

  /// 学期名压成 `25-26-1`（2026-11-04 用户 m19892 #1）。
  ///
  /// 教务给的是 `2025-2026 第1学期`，在标题行里占 13 个字符，
  /// 和右边的「N 门」挤在一起时容易省略；短格式与选择器的标签统一。
  String _shortSemName(String raw) {
    final m = RegExp(r'(\d{4})-(\d{4})').firstMatch(raw);
    if (m == null) return raw;
    final a = m.group(1)!.substring(2);
    final b = m.group(2)!.substring(2);
    // 兼容「第2学期」、教务短格式「2025-2026-2」和中文「一/二」。
    final half = RegExp(r'第\s*([12])').firstMatch(raw)?.group(1) ??
        RegExp(r'^\s*\d{4}-\d{4}-([12])\s*$').firstMatch(raw)?.group(1) ??
        (raw.contains('一') ? '1' : (raw.contains('二') ? '2' : '1'));
    return '$a-$b-$half';
  }

  List<Map<String, dynamic>> _semesterCourses(Map<String, dynamic> sem) {
    final raw = (sem['courses'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  List<Map<String, dynamic>> _visibleCourses(
      List<Map<String, dynamic>> courses) {
    final q = _keyword.trim().toLowerCase();
    var list = courses.where((c) {
      if (q.isNotEmpty) {
        final name = (c['kcmc'] ?? '').toString().toLowerCase();
        final type = (c['kcxzmc'] ?? '').toString().toLowerCase();
        final teacher = (c['jsxm'] ?? '').toString().toLowerCase();
        if (!name.contains(q) && !type.contains(q) && !teacher.contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    // 2026-11-04（用户 m20455 #5）：排序功能整体移除。
    // 保留教务返回的原始顺序 —— 学期内按课程号，找课靠搜索不靠排序。
    return list;
  }

  /// 搜索框（2026-11-04 用户 m20455 #5）。
  ///
  /// 用户原话：「成绩页面搜索框优化，压缩并且去除排序功能」。
  /// 原来是一个整块卡片：上面一行输入框、下面一行排序菜单，占了一百多 dp。
  /// 现在压成 38 高的单行、不带排序菜单，与学期选择器并排。
  /// 排序本来就要点两次才用得上，默认顺序保留教务返回顺序（学期内按课程号）。
  Widget _buildSearchField() {
    final t = context.tokens;
    final radius =
        BorderRadius.circular(t.isAiry ? t.radiusMd : AppTheme.radiusSm);
    final textHeight =
        MediaQuery.textScalerOf(context).scale(AppTheme.fontSmall);
    return SizedBox(
      height: t.isAiry
          ? (textHeight + 30).clamp(48.0, double.infinity)
          : textHeight + 26,
      child: TextField(
        controller: _search,
        onChanged: (v) => setState(() => _keyword = v),
        decoration: InputDecoration(
          hintText: _compactFilters ? S.tr('课程 / 教师') : S.tr('搜索课程 / 教师'),
          isDense: true,
          filled: true,
          fillColor: context.surfaceColor,
          prefixIcon:
              Icon(Icons.search_rounded, size: 17, color: context.textTertiary),
          prefixIconConstraints: t.isAiry
              ? const BoxConstraints(minWidth: 40, minHeight: 48)
              : const BoxConstraints(minWidth: 32, minHeight: 32),
          suffixIcon: _keyword.isEmpty
              ? null
              : IconButton(
                  tooltip: S.tr('清除搜索'),
                  icon: const Icon(Icons.close_rounded, size: 15),
                  padding: EdgeInsets.zero,
                  constraints: t.isAiry
                      ? const BoxConstraints(minWidth: 44, minHeight: 44)
                      : const BoxConstraints(minWidth: 30, minHeight: 30),
                  onPressed: () {
                    _search.clear();
                    setState(() => _keyword = '');
                  },
                ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          border: OutlineInputBorder(
            borderRadius: radius,
            borderSide: t.isAiry
                ? BorderSide.none
                : BorderSide(color: context.borderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: radius,
            borderSide: t.isAiry
                ? BorderSide.none
                : BorderSide(color: context.borderColor),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: radius,
            borderSide: BorderSide(color: context.actionColor),
          ),
        ),
        style: const TextStyle(fontSize: AppTheme.fontSmall),
      ),
    );
  }

  /// 单门课程卡片：课程名 + 「类型 · 学分 · 绩点」，右侧大号分数（按分段着色）。
  Widget _buildCourseTile(Map<String, dynamic> course) {
    final name = (course['kcmc'] ?? '').toString().trim();
    final type = (course['kcxzmc'] ?? '').toString().trim();
    final teacher = (course['jsxm'] ?? '').toString().trim();
    final xf = _asDouble(course['xf']).toStringAsFixed(1);
    final jd = _asDouble(course['jd']).toStringAsFixed(1);
    final rawScore = course['cj']?.toString().trim() ?? '';
    final score = rawScore.isEmpty ? '—' : rawScore;
    final meta = [
      if (type.isNotEmpty) type,
      S.trArgs('{c} 学分', {'c': xf}),
      S.trArgs('绩点 {g}', {'g': jd}),
      if (teacher.isNotEmpty) teacher,
    ].join(' · ');

    final airy = context.tokens.isAiry;
    final line = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name.isEmpty ? S.tr('未知课程') : name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTheme.fontTitle,
                  fontWeight: FontWeight.w600,
                  color: context.textPrimary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                meta,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  height: 1.35,
                  color: context.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        // 展示教务原始结果。文字等级和长成绩不挤出课程名。
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * .29,
          ),
          child: Text(
            score,
            textAlign: airy ? TextAlign.end : null,
            style: TextStyle(
              fontSize:
                  airy && _scoreNum(score) == null ? AppTheme.fontBody : 22,
              fontWeight: FontWeight.w700,
              fontFeatures: airy ? const [FontFeature.tabularFigures()] : null,
              color: _scoreColor(score),
            ),
          ),
        ),
      ],
    );
    if (airy) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 12),
        child: line,
      );
    }
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      radius: AppTheme.radiusMd,
      child: line,
    );
  }

  double _asDouble(Object? v) {
    if (v is num) return v.toDouble();
    return double.tryParse('$v') ?? 0;
  }

  void _showGpaInfo() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.tr('绩点怎么算')),
        content: Text(
          S.tr('总览默认只统计必修课：绩点 = Σ(必修学分 × 教务绩点) ÷ Σ必修学分，'
              '加权 = Σ(必修学分 × 分数) ÷ Σ参与计算的必修学分。\n\n'
              '选修课按用户所在学校的评奖口径单列（点「全部 / 选修」展开看），'
              '不并入主视图。\n\n'
              '加权平均只计入有数字成绩的课程；「优秀 / 良好 / 通过」这类等级制'
              '成绩没有可换算的数值，不计入平均，也不影响绩点以外的数字。\n\n'
              '课程学分、绩点全部来自教务成绩查询结果，App 不自行换算；'
              '是否及格由学校认定，本页只呈现原始分数与学分。'),
          style: const TextStyle(fontSize: AppTheme.fontBody, height: 1.55),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(S.tr('知道了')),
          ),
        ],
      ),
    );
  }

  double? _scoreNum(String raw) {
    final m = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(raw.trim());
    return m == null ? null : double.tryParse(m.group(0)!);
  }

  /// 分数着色：≥90 标绿（高分）、<60 标红（低分）、其余用正文色。
  /// 注意这是**分数段着色**，不表达「及格/不及格」—— 见 m18409 #5。
  Color _scoreColor(String score) {
    final normal = context.textPrimary;
    final n = _scoreNum(score);
    if (n == null) return normal;
    if (n >= 60 && n < 90) return normal;
    final tone = n >= 90 ? context.successColor : context.dangerColor;
    // 亮色套件的高饱和绿、粉在卡片上太浅，适当混入正文色。
    return Color.lerp(tone, normal, context.isDark ? .15 : .45)!;
  }

  Widget _emptyState(IconData icon, String text) {
    // 空态统一走共享组件（2026-10-20）
    return EmptyState(
      icon: icon,
      artVariant: icon == Icons.search_off_rounded
          ? EmptyArtVariant.search
          : EmptyArtVariant.report,
      message: text,
    );
  }
}
