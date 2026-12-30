import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/academic_term.dart';
import '../../providers/user_config_provider.dart';
import '../../services/api_service.dart';
import '../../services/app_locale.dart';
import '../../services/auth_gate.dart';
import '../../services/campus/jwgl_client.dart' show CampusException;
import '../../services/storage_service.dart';
import '../../services/textbook_storage.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_card.dart';
import '../../widgets/campus_card_header.dart';
import '../../widgets/deer_art.dart';
import '../../widgets/empty_state_art.dart';
import '../../widgets/local_result_search.dart';
import '../../widgets/semester_picker.dart';
import '../../widgets/state_views.dart';
import '../../widgets/style_chrome.dart';

/// 查询教务「教材预订」。从课表进入时，只在该课程的教材里检索。
class TextbookPage extends ConsumerStatefulWidget {
  const TextbookPage({super.key, this.courseName});
  final String? courseName;

  @override
  ConsumerState<TextbookPage> createState() => _TextbookPageState();
}

final textbookApiProvider = Provider((ref) => ApiService.fetchTextbooks);

class _TextbookPageState extends ConsumerState<TextbookPage> {
  final _revision = StorageService.accountRevision.value;
  bool get _sameAccount => _revision == StorageService.accountRevision.value;
  bool get _active => mounted && _sameAccount;
  final _search = TextEditingController();
  final _scroll = ScrollController();
  // 统一学年口径。1 月仍属上一年第一学期。
  final _options = recentAcademicTerms(8);
  int _termIndex = 0;
  AcademicTerm get _term => _options[_termIndex];
  String get _selectedLabel => shortTermLabel(_term);

  bool _checking = true;
  bool _credentialBound = false;
  bool _loading = false;
  int _seconds = 0;
  Timer? _timer;
  Timer? _copyReset;
  Map<String, dynamic>? _copied;

  List<Map<String, dynamic>> _books = [];
  String? _semester;
  bool _fromCache = false;
  DateTime? _cacheUpdatedAt;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    StorageService.accountRevision.addListener(_clearOwner);
    _bootstrap();
  }

  void _resetResults() {
    _copyReset?.cancel();
    _copied = null;
    _search.clear();
    _books = [];
    _semester = null;
    _fromCache = false;
    _cacheUpdatedAt = null;
    _errorText = null;
  }

  void _clearOwner() {
    _timer?.cancel();
    setState(() {
      _resetResults();
      _credentialBound = false;
      _checking = false;
      _loading = false;
    });
  }

  @override
  void dispose() {
    StorageService.accountRevision.removeListener(_clearOwner);
    _search.dispose();
    _scroll.dispose();
    _copyReset?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final config = await ref.read(userConfigProvider.notifier).ensureLoaded();
    if (!_active) return;
    _credentialBound = config.username.trim().isNotEmpty;
    if (_credentialBound) await _readCache();
    if (!_active) return;
    setState(() => _checking = false);
    if (_credentialBound && _books.isEmpty) await _query();
  }

  Future<void> _readCache() async {
    final term = _term;
    final saved =
        await TextbookStorage.loadSnapshot(year: term.xnm, term: term.xqm);
    if (!_active || term != _term || saved.books.isEmpty) return;
    _books = saved.books;
    _semester = saved.semester;
    _cacheUpdatedAt = saved.updatedAt;
    _fromCache = true;
  }

  Future<void> _pickSemester() async {
    if (!_canQuery) return;
    // 清除搜索框自己的焦点，避免滚轮关闭后输入法盖住新学期的列表。
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await showSemesterPicker(context,
        labels: _options.map(shortTermLabel).toList(),
        currentIndex: _termIndex);
    if (picked == null || !_active || !_canQuery) return;
    if (picked != _termIndex) {
      setState(() {
        _termIndex = picked;
        _resetResults();
        _checking = true;
      });
      await _readCache();
      if (!_active) return;
      setState(() => _checking = false);
    }
    await _query();
  }

  bool get _canQuery =>
      _sameAccount && _credentialBound && !_checking && !_loading;

  Future<void> _query() async {
    // 学期和账号同时限定本次请求。刷新时仍可检索已有记录。
    if (!mounted || !_canQuery) return;
    final term = _term;
    setState(() {
      _loading = true;
      _seconds = 0;
      _errorText = null;
    });
    if (_books.isEmpty) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (_active) setState(() => _seconds++);
      });
    }
    try {
      final resp =
          await ref.read(textbookApiProvider)(xnm: term.xnm, xqm: term.xqm);
      if (!_active || _term != term) return;
      final data = resp['data'];
      if (data is! Map || data['success'] == false || data['books'] is! List) {
        throw const FormatException();
      }
      final parsed = (data['books'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final semester = data['semester']?.toString().trim();
      await TextbookStorage.saveBooks(parsed,
          year: term.xnm,
          term: term.xqm,
          revision: _revision,
          semester: semester);
      if (!_active || _term != term) return;
      setState(() {
        _books = parsed;
        _semester = semester;
        _fromCache = false;
        _cacheUpdatedAt = null;
        if (_visibleBooks.isEmpty) _search.clear();
      });
    } catch (e) {
      if (!_active || _term != term) return;
      // 不把 URL、堆栈或教务响应原文带到页面。
      final auth = e is CampusException && e.needRelogin ||
          e.toString() == 'Exception: ${AuthGate.loginRequiredMessage}';
      final message = S.tr(auth
          ? '请到「我的」重新登录后刷新教材'
          : _books.isEmpty
              ? '查询失败，请稍后重试'
              : '未能刷新，已保留上次的教材记录');
      setState(() => _errorText = message);
      if (_scroll.hasClients && _scroll.offset > 24) _toast(message);
    } finally {
      _timer?.cancel();
      if (_active && _term == term) setState(() => _loading = false);
    }
  }

  void _toast(String msg) {
    if (!_active) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _copyBook(Map<String, dynamic> row) async {
    if (!_active) return;
    try {
      await Clipboard.setData(ClipboardData(text: _field(row, 'book')));
      if (!_active || !_books.contains(row)) return;
      _copyReset?.cancel();
      setState(() => _copied = row);
      _copyReset = Timer(const Duration(seconds: 3), () {
        if (_active) setState(() => _copied = null);
      });
    } catch (_) {
      if (!_active || !_books.contains(row)) return;
      _copyReset?.cancel();
      setState(() => _copied = null);
      _toast(S.tr('教材信息复制失败，请重试'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return StyledPageScaffold(
      appBar: AppBar(
        title: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(S.tr('我的教材'),
                style: const TextStyle(fontWeight: FontWeight.bold))),
        backgroundColor: t.isAiry ? t.canvas : context.styledBarColor,
        foregroundColor: t.isAiry ? t.ink : context.actionColor,
        scrolledUnderElevation: t.isAiry ? 0 : null,
        elevation: 0,
        actions: [
          if (_sameAccount && _credentialBound)
            IconButton(
                onPressed: _canQuery ? _query : null,
                tooltip: S.tr('刷新教材'),
                icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: SafeArea(top: false, child: _body()),
    );
  }

  Widget _body() {
    if (!_sameAccount) {
      return AppEmptyState(
          variant: EmptyArtVariant.lock, title: S.tr('账号已切换，请重新打开页面'));
    }
    if (_checking) return const LoadingState();
    if (!_credentialBound) {
      return AppEmptyState(
          variant: EmptyArtVariant.lock,
          title: S.tr('请先登录统一认证账号'),
          subtitle: S.tr('请到「我的」登录后查看教材'));
    }
    final airy = context.tokens.isAiry;
    final all = _visibleBooks;
    final filtered = _matches(all);
    final gap = airy ? 16.0 : 20.0;
    final conciseHint =
        MediaQuery.textScalerOf(context).scale(AppTheme.fontSmall) * 14 >
            MediaQuery.sizeOf(context).width - gap * 2 - 60;
    return CustomScrollView(
        controller: _scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(
              child: Padding(
                  padding: EdgeInsets.fromLTRB(gap, airy ? 12 : 16, gap, 12),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _selector(all.length),
                        if (_loading && _books.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          LinearProgressIndicator(
                              semanticsLabel: S.tr('刷新教材'), minHeight: 3),
                        ],
                        if (_errorText != null && _books.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Semantics(
                              liveRegion: true,
                              child: Text(_errorText!,
                                  style: TextStyle(
                                      color: context.dangerColor,
                                      fontSize: AppTheme.fontSmall))),
                        ],
                        if (all.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Semantics(
                              hint: conciseHint ? S.tr('搜教材、课程或教师') : null,
                              child: LocalResultSearch(
                                  controller: _search,
                                  hint:
                                      S.tr(conciseHint ? '查找教材' : '搜教材、课程或教师'),
                                  onChanged: () => setState(() {}))),
                          if (_search.text.trim().isNotEmpty &&
                              filtered.isNotEmpty)
                            Padding(
                                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                                child: Semantics(
                                    liveRegion: true,
                                    child: Text(
                                        S.trArgs('找到 {n} 条，共 {total} 条', {
                                          'n': filtered.length,
                                          'total': all.length
                                        }),
                                        style: TextStyle(
                                            color: context.textSecondary,
                                            fontSize: AppTheme.fontSmall)))),
                        ]
                      ]))),
          if (filtered.isEmpty)
            SliverToBoxAdapter(child: _emptyState(searching: all.isNotEmpty))
          else
            SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: gap),
                sliver: SliverList.builder(
                    itemCount: filtered.length,
                    itemBuilder: (_, index) =>
                        _buildBookCard(filtered[index]))),
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
        ]);
  }

  String get _source {
    if (!_fromCache) return S.tr('教务系统');
    final stamp = _cacheUpdatedAt?.toLocal();
    if (stamp == null) return S.tr('本机缓存');
    String two(int n) => n.toString().padLeft(2, '0');
    return S.trArgs('缓存于 {time}', {
      'time':
          '${stamp.month}/${stamp.day} ${two(stamp.hour)}:${two(stamp.minute)}'
    });
  }

  Widget _selector(int count) {
    final t = context.tokens;
    final illustrated = t.isAiry && count > 0;
    final fg = illustrated ? t.actionInk : context.textPrimary;
    final title = Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.date_range_rounded, size: illustrated ? 17 : 20, color: fg),
      const SizedBox(width: 7),
      Expanded(
          child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(_selectedLabel,
                      style: TextStyle(
                          fontSize: AppTheme.fontBody,
                          fontWeight: FontWeight.w600,
                          color: fg))))),
      const SizedBox(width: 4),
      Icon(Icons.keyboard_arrow_down_rounded, size: 21, color: fg)
    ]);
    final muted =
        TextStyle(color: context.textSecondary, fontSize: AppTheme.fontSmall);
    final showSemester =
        count > 0 && !illustrated && _semester?.isNotEmpty == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
          radius: illustrated ? AppTheme.radiusLg : AppTheme.radiusMd,
          bordered: !t.isAiry,
          clipBehavior: Clip.antiAlias,
          child: Semantics(
              label: S.tr('选择学期'),
              button: true,
              child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                      onTap: _canQuery ? _pickSemester : null,
                      child: illustrated
                          ? CampusCardHeader(
                              scene: CampusScene.textbooks,
                              actions: Text(_source, style: muted),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ConstrainedBox(
                                        constraints:
                                            const BoxConstraints(maxWidth: 148),
                                        child: title),
                                    const SizedBox(height: 6),
                                    FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                            S.trArgs('{n} 条教材记录', {'n': count}),
                                            style: TextStyle(
                                                fontSize: 22,
                                                fontWeight: FontWeight.w700,
                                                height: 1.25,
                                                color: t.ink))),
                                  ]))
                          : Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 14),
                              child: title))))),
      if (!illustrated && (_fromCache || showSemester))
        Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(
                [
                  if (showSemester) _semester!,
                  if (_fromCache) _source,
                ].join(' · '),
                style: muted)),
    ]);
  }

  Widget _emptyState({required bool searching}) {
    if (searching) {
      return AppEmptyState(
          variant: EmptyArtVariant.search,
          compact: true,
          title: S.tr('没有找到匹配的教材'),
          actionLabel: S.tr('清除搜索'),
          onAction: () {
            FocusScope.of(context).unfocus();
            setState(_search.clear);
          });
    }
    if (_loading && _books.isEmpty) {
      return Padding(
          padding: const EdgeInsets.fromLTRB(28, 60, 28, 8),
          child: Column(children: [
            const CircularProgressIndicator(strokeWidth: 2.5),
            const SizedBox(height: 14),
            Text(S.trArgs('正在获取教材信息，已等待 {n} 秒', {'n': _seconds}),
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: AppTheme.fontSmall, color: context.textSecondary))
          ]));
    }
    if (_errorText != null && _books.isEmpty) {
      return AppEmptyState(
          variant: EmptyArtVariant.offline,
          title: _errorText!,
          actionLabel: S.tr('重新获取'),
          onAction: _query);
    }
    final course = widget.courseName?.trim() ?? '';
    return AppEmptyState(
        variant: EmptyArtVariant.book,
        title: S.tr('暂无教材'),
        subtitle: course.isNotEmpty
            ? S.trArgs('本学期未查到「{course}」的教材', {'course': course})
            : S.tr('本学期没有查到教材预订记录'),
        actionLabel: S.tr('选择学期'),
        onAction: _canQuery ? _pickSemester : null);
  }

  static String _field(Map<String, dynamic> row, String key) =>
      row[key]?.toString().trim() ?? '';

  List<Map<String, dynamic>> _matches(List<Map<String, dynamic>> books) {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return books;
    final words = query.split(RegExp(r'\s+'));
    return books.where((b) {
      final text = ['name', 'book', 'teacher']
          .map((k) => _field(b, k))
          .join(' ')
          .toLowerCase();
      return words.every(text.contains);
    }).toList();
  }

  /// 实际展示的教材：**只保留「当前选中的学期」且「确实有教材」的条目**。
  ///
  /// 两条过滤都来自用户实测反馈：
  ///   ① 列表里混着**无教材的课程**（教材信息为空）→ 不该显示；
  ///   ② 列表里可能混着**其它学期**的教材 → 「按学期」应表现为**筛选**，而不是分组平铺。
  ///
  /// 过滤刻意保守：**只有条目确实带了学期字段、且与选中值不一致时才剔除**；
  /// 拿不到学期字段的条目一律保留 —— 否则一旦教务返回的字段名对不上，会把内容全过滤光。
  List<Map<String, dynamic>> get _visibleBooks {
    final sem = _term.xnm;
    final term = _term.xqm;
    final filtered = _books.where((b) {
      if (widget.courseName != null &&
          _field(b, 'name') != widget.courseName!.trim()) {
        return false;
      }
      // ① 没有教材信息 → 不显示
      if (_field(b, 'book').isEmpty) return false;
      // ② 学期不匹配 → 不显示（字段缺失时不参与判断）
      final bs = _field(b, 'semester');
      final bt = _field(b, 'term');
      if (bs.isNotEmpty && !_sameSemester(bs, sem)) return false;
      if (bt.isNotEmpty && !_sameTerm(bt, term)) return false;
      return true;
    }).toList();

    return filtered;
  }

  /// 学年比较：兼容 `2026` / `2026-2027` / `2026学年` 等写法（取其中的四位年份）。
  static bool _sameSemester(String got, String want) {
    if (got == want) return true;
    final g = RegExp(r'\d{4}').firstMatch(got)?.group(0);
    final w = RegExp(r'\d{4}').firstMatch(want)?.group(0);
    return g != null && w != null && g == w;
  }

  /// 学期比较：兼容编码（3 = 第一学期 / 12 = 第二学期）与 `1`/`2`、`第一学期` 等写法。
  static bool _sameTerm(String got, String want) {
    if (got == want) return true;
    int? norm(String s) {
      if (s.contains('一') || s == '第1学期' || s == '1' || s == '3') return 1;
      if (s.contains('二') || s == '第2学期' || s == '2' || s == '12') return 2;
      return null;
    }

    final g = norm(got);
    final w = norm(want);
    return g != null && g == w;
  }

  Widget _buildBookCard(Map<String, dynamic> b) {
    final t = context.tokens;
    final muted = context.textSecondary;
    final name = _field(b, 'name');
    final teacher = _field(b, 'teacher');
    final nature = _field(b, 'nature');
    final book = _field(b, 'book');
    final copied = identical(_copied, b);
    final room = _field(b, 'classroom');
    final status = _field(b, 'status');
    final meta = [
      if (nature.isNotEmpty) nature,
      if (teacher.isNotEmpty) teacher
    ].join(' · ');
    final ink = t.isAiry ? t.actionInk : context.actionColor;
    final small =
        TextStyle(color: muted, fontSize: AppTheme.fontSmall, height: 1.45);
    return AppCard(
        radius: t.isAiry ? AppTheme.radiusLg : AppTheme.radiusMd,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        margin: const EdgeInsets.only(bottom: 12),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(
              spacing: 10,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(name.isEmpty ? S.tr('未知课程') : name,
                    style: TextStyle(
                        fontSize: AppTheme.fontTitle,
                        fontWeight: FontWeight.w700,
                        color: context.textPrimary)),
                if (status.isNotEmpty)
                  Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                          color: muted.withValues(alpha: .09),
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusSm)),
                      child: Text(status,
                          style: small.copyWith(fontWeight: FontWeight.w500))),
              ]),
          if (meta.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(meta, style: small),
          ],
          const SizedBox(height: 10),
          Container(
              decoration: t.isAiry
                  ? BoxDecoration(
                      color: t.actionInk
                          .withValues(alpha: context.isDark ? .11 : .055),
                      borderRadius: BorderRadius.circular(t.radiusSm))
                  : null,
              padding: t.isAiry ? const EdgeInsets.only(left: 10) : null,
              child: Row(children: [
                Icon(Icons.auto_stories_outlined, size: 18, color: ink),
                const SizedBox(width: 8),
                Expanded(
                    child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(book,
                            style: TextStyle(
                                color: context.textPrimary,
                                fontSize: AppTheme.fontBody,
                                height: 1.45)))),
                Semantics(
                    liveRegion: copied,
                    child: IconButton(
                        onPressed: () => _copyBook(b),
                        tooltip: S.tr(copied ? '已复制教材信息' : '复制教材信息'),
                        icon: Icon(
                            copied ? Icons.check_rounded : Icons.copy_rounded,
                            color: ink,
                            size: copied ? 23 : 18)))
              ])),
          if (room.isNotEmpty) ...[
            const SizedBox(height: 9),
            Row(children: [
              Icon(Icons.place_outlined, color: muted, size: 16),
              const SizedBox(width: 4),
              Expanded(child: Text(room, style: small))
            ]),
          ],
        ]));
  }
}
