import '../widgets/bisque_drip_chrome.dart';
import '../widgets/lilac_bento_chrome.dart';
import '../widgets/liquid_chrome.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/stub_club_chrome.dart';
import 'course/course_actions.dart';
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/course_model.dart';
import '../models/course_table.dart';
import '../services/course_reminder_service.dart';
import '../services/course_storage.dart';
import '../services/exam_storage.dart';
import 'tools/exam_query_page.dart' show ExamSync, WeekExam, WeekExamBar;
import '../services/course_transfer_service.dart';
import '../services/auth_gate.dart';
import '../services/api_service.dart';
import '../services/course_sync_service.dart';
import '../services/app_locale.dart';
import '../services/pdf/course_pdf_parser.dart';
import '../services/pdf/mini_pdf.dart';
import '../services/campus/jwgl_client.dart' show CampusException;
import '../services/campus/sygl_client.dart';
import '../services/labs/lab_room_resolver.dart';
import '../services/widget_sync_service.dart';
import '../providers/course_provider.dart';
import '../services/course_todo_service.dart';
import '../services/current_tab.dart';
import 'notification_reminder_page.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/course_background.dart';
import '../widgets/course_scheme_picker.dart';
import '../widgets/style_chrome.dart';
import '../widgets/tie_dye_patchwork.dart';
import '../widgets/course_day_header.dart';
import '../widgets/coach_tip.dart';
import 'class_picker_page.dart';
import '../widgets/course_date_picker.dart';
import 'course/course_form_sheet.dart';
import 'tools/course_table_settings_page.dart';
import 'tools/timetable_search_page.dart';
import '../widgets/course_grid_widgets.dart';
import '../widgets/semester_picker.dart';
import 'package:image_picker/image_picker.dart';
import '../services/ocr/course_ocr_engine.dart';
import '../services/ocr/recognized_course.dart';
import 'course/image_import_dialog.dart';
import '../widgets/app_rating_dialog.dart';
import '../services/invite_service.dart';

part 'course_import_sheet.dart';
part 'course_semester_dialog.dart';
part 'course_lab_dialog.dart';

/// 导入新课表弹窗里「学年学期」滚轮的可选项：`25-26-1` / `25-26-2` / …
///
/// 2026-11-04（用户 m20455 #4）：原来是两个 DropdownButton，改成滚轮后
/// 需要一个「标签 ↔ (xnm, xqm)」的映射。标签格式与成绩页 [shortTermLabel]
/// 完全一致，避免同一件事两种写法。
String _pad2(int v) => v.toString().padLeft(2, '0');

List<String> _semesterOptions(List<int> years) {
  final out = <String>[];
  for (final y in years) {
    out.add('${_pad2(y % 100)}-${_pad2((y + 1) % 100)}-1');
    out.add('${_pad2(y % 100)}-${_pad2((y + 1) % 100)}-2');
  }
  return out;
}

/// `25-26-1` → `('2025', '3')`；`25-26-2` → `('2025', '12')`。
(String, String) _parseSemesterOption(String label) {
  final parts = label.split('-');
  if (parts.length < 3) return ('${DateTime.now().year}', '3');
  final year = 2000 + (int.tryParse(parts[0]) ?? DateTime.now().year % 100);
  final half = int.tryParse(parts[2]) ?? 1;
  return ('$year', half == 1 ? '3' : '12');
}

int _semesterOptionIndex(List<int> years, String xnm, String xqm) {
  final y = int.tryParse(xnm) ?? DateTime.now().year;
  final want =
      '${_pad2(y % 100)}-${_pad2((y + 1) % 100)}-${xqm == '3' ? 1 : 2}';
  final i = _semesterOptions(years).indexOf(want);
  return i < 0 ? 0 : i;
}

String _semesterLabel(String xnm, String xqm) {
  final y = int.tryParse(xnm) ?? DateTime.now().year;
  return '${_pad2(y % 100)}-${_pad2((y + 1) % 100)}-${xqm == '3' ? 1 : 2}';
}

/// 「HH:mm」时刻格式（调整上课时间用）。
///
/// 半角冒号、两位时分，24 小时制。全角冒号与「8点」这类写法一律拒收 ——
/// `CourseStorage.loadSlotEndMap` 的过滤条件是 `last.contains(':')`，
/// 全角冒号会**通过**那个判断但取到错值，所以必须在入口拦住。
final RegExp _kClockRe = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');

class CourseTableHomePage extends ConsumerStatefulWidget {
  const CourseTableHomePage({super.key, this.initialDate});
  final DateTime? initialDate;

  @override
  ConsumerState<CourseTableHomePage> createState() =>
      _CourseTableHomePageState();
}

class _CourseTableHomePageState extends ConsumerState<CourseTableHomePage> {
  /// 本会话是否已自动提示过「教务课表内部冲突」（避免反复弹）。
  bool _warnedSelfConflict = false;

  // ---------------- 功能教程锚点（v1.9.0）----------------
  // 用 GlobalKey 标记要讲解的按钮，教程浮层据此取屏幕坐标做高亮挖洞。
  final GlobalKey _kAlarmBtn = GlobalKey();
  final GlobalKey _kMoreBtn = GlobalKey();

  List<Course> _courses = [];

  /// 正在手动同步课表（刷新键转圈 + 挡住重复点击）。
  bool _syncing = false;

  // ---------- 多课表 ----------
  /// 当前激活那份课表的 id 与名字；以及展开面板里列出的全部课表。
  String _activeTableId = '';
  String _tableName = '我的课表';
  List<CourseTable> _tables = const [];

  /// 顶部「课表名」下方的切换面板是否展开（向下展开，不用居中弹窗）。
  bool _tablePanelOpen = false;

  /// 正在导入课表（v1.6.8）：抓教务期间盖一层加载遮罩，避免"点了没反应"。
  bool _importing = false;

  /// 第 9 条 A：首次进课表页时指向右上角导入按钮的引导气泡。
  bool _showImportTip = false;
  bool _hintDismissed = false;
  void _dismissCourseHint() {
    if (_hintDismissed) return;
    setState(() => _hintDismissed = true);
    unawaited(StorageService.saveGuideSeen('course_long_press_closed'));
  }

  late int _selectedWeek;
  DateTime? _semesterStart;

  /// v2.4.0：改为 getter——原先 `final` 只在 initState 取一次，
  /// App 跨零点仍在后台时「今天」永远停在启动那天（高亮、今日课程判定全错）。
  int get _todayWeekday => DateTime.now().weekday;
  late final PageController _pageController;

  /// 上课时间块（可自定义并持久化）；未自定义时用默认表。
  List<Map<String, dynamic>> _examRows = [];

  Future<void> _reloadExams() async {
    final version = ExamStorage.revision.value;
    final rows = await ExamStorage.loadExams();
    if (mounted && version == ExamStorage.revision.value) {
      setState(() => _examRows = rows);
    }
  }

  List<CourseBlock> _blocks = List.of(kDefaultCourseBlocks);

  DateTime get _effectiveStart =>
      _semesterStart ?? CourseStorage.defaultSemesterStart(DateTime.now());

  @override
  void initState() {
    super.initState();
    unawaited(
        StorageService.loadGuideSeen('course_long_press_closed').then((seen) {
      if (mounted && seen) setState(() => _hintDismissed = true);
    }));
    ExamStorage.revision.addListener(_reloadExams);
    unawaited(_reloadExams());
    _selectedWeek = CourseStorage.teachingWeek(DateTime.now(), _effectiveStart);
    _pageController = PageController(
      initialPage: (_selectedWeek - 1)
          .clamp(0, CourseStorage.weekPageCount(_todayWeekday) - 1),
    );
    _loadTimeBlocks();
    _loadSemesterStart();
    // 预热时照常加载：各页预热间隔 400ms，课表抓取不会与其他页撞在一起，
    // 而切过去时课表已渲染好 → 没有闪动。
    _load();
    // 引导弹窗改由「用户真正切到本页」触发（App 启动会预热所有 Tab）。
    _unsubEntered = CurrentTab.addListener(_onEntered);
    // 初次进入课表：引导挑背景色（原来的「教务系统 00:00-6:00 关闭」提示已去掉，
    // 那个限制现在不存在了 —— 2026-10-26）
    // 引导延后到「用户真正切到课表页」时再弹（见 [_onEntered]）——
    // App 启动会预热所有 Tab，若在 initState 弹就会在启动时误弹。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 启动即停在课表页：也算一次进入；其余情况由 [_onEntered] 计数。
      if (_isUserFacingPage && !_countedThisVisit) {
        _countedThisVisit = true;
        unawaited(_onEnterCoursePage());
      }
    });
    _ratingConfigFuture = _refreshRatingConfig();
  }

  /// 静默拉取五星评价开关；失败不关闭（保守默认开启）。
  Future<void> _refreshRatingConfig() async {
    final cfg = await InviteService.fetchConfig();
    if (!mounted) return;
    if (cfg != null) {
      _ratingEnabled = cfg['egg_enabled'] != false;
    }
    _ratingConfigReady = true;
  }

  int _visit = 0;
  int _ratingVisit = -1;
  Future<void> _promptQueue = Future.value();

  bool get _canPrompt =>
      mounted &&
      _isUserFacingPage &&
      ModalRoute.of(context)?.isCurrent == true &&
      !_showImportTip;

  Future<void> _onEnterCoursePage() async {
    final visit = ++_visit;
    unawaited(ExamSync.refresh());
    await _ratingConfigFuture;
    if (visit != _visit || !mounted || !_isUserFacingPage) return;
    if (_ratingEnabled) await _bumpCourseEntryCount();
    if (visit == _visit && mounted) _queuePrompts(entering: true);
  }

  void _queuePrompts({bool entering = false}) {
    final visit = _visit;
    bool ready() => visit == _visit && _canPrompt;
    _promptQueue = _promptQueue.then((_) async {
      if (!ready()) return;
      await _maybeShowWelcome();
      if (!ready()) return;
      await _maybeAskSemesterStart();
      if (!ready()) return;
      await _maybeWarnSelfConflicts();
      if (!entering || !ready()) return;
      if (_ratingEnabled) await _maybeShowRating();
      if (ready()) await _maybeShowImportTip();
    }).catchError((Object error, StackTrace trace) {
      FlutterError.reportError(
          FlutterErrorDetails(exception: error, stack: trace));
    });
  }

  Future<void> _maybeShowImportTip() async {
    if (!mounted || _showImportTip) return;
    if (await StorageService.loadGuideSeen('course_import')) return;
    if (!_canPrompt) return;
    setState(() => _showImportTip = true);
  }

  Future<void> _dismissImportTip() async {
    await StorageService.saveGuideSeen('course_import');
    if (!mounted) return;
    setState(() => _showImportTip = false);
    _queuePrompts();
  }

  /// 评价触发的四道档位（2026-11-27 用户要求：10 / 50 / 100 / 200 次点击）。
  /// 点「以后再说」就升一档，四档都过了就不再打扰 —— 越用越熟的人才值得问。
  static const List<int> _kRatingThresholds = [10, 50, 100, 200];

  Future<void> _bumpCourseEntryCount() async {
    if (_entryCounting) return;
    _entryCounting = true;
    try {
      final count = await StorageService.loadCourseRatingEntryCount();
      await StorageService.saveCourseRatingEntryCount(count + 1);
    } finally {
      _entryCounting = false;
    }
  }

  Future<void> _maybeShowRating() async {
    if (!_ratingEnabled ||
        !_ratingConfigReady ||
        _ratingBusy ||
        _welcomeOpen ||
        _welcomeBusy ||
        _semesterOpen ||
        _conflictOpen ||
        !mounted) {
      return;
    }
    final visit = _visit;
    if (_ratingDone || _ratingVisit == visit || !_canPrompt) return;
    // 评价要上报到控制端；未登录时不弹，避免用户点星后服务端静默丢数据。
    if (!await AuthGate.isLoggedIn()) return;
    if (await StorageService.loadCourseRatingShown()) {
      _ratingDone = true;
      return;
    }
    final snoozeUntil = await StorageService.loadCourseRatingSnoozeUntil();
    if (snoozeUntil != null && DateTime.now().isBefore(snoozeUntil)) {
      return;
    }
    final count = await StorageService.loadCourseRatingEntryCount();
    final stage = await StorageService.loadCourseRatingStage();
    // 四档都问过了：不再打扰（想再问只能等下一个大版本）。
    if (stage >= _kRatingThresholds.length) return;
    final threshold = _kRatingThresholds[stage];
    // 等待期间可能弹了配色引导，或另一路已开始弹评价：再检查一次。
    if (!_canPrompt ||
        visit != _visit ||
        _ratingVisit == visit ||
        _ratingBusy ||
        _welcomeOpen ||
        _welcomeBusy ||
        _semesterOpen ||
        _conflictOpen ||
        count < threshold) {
      return;
    }
    _ratingVisit = visit;
    _ratingBusy = true;
    try {
      if (!mounted) return;
      final rated = await AppRatingDialog.show(context);
      if (!mounted) return;
      if (rated == true) {
        // 真正点过星才永久标记。
        await StorageService.saveCourseRatingShown(true);
        _ratingDone = true;
      } else {
        final next =
            _kRatingThresholds.indexWhere((threshold) => threshold > count);
        await StorageService.saveCourseRatingStage(
          next == -1 ? _kRatingThresholds.length : next,
        );
      }
    } finally {
      _ratingBusy = false;
    }
  }

  /// 读取自定义上课时间块（允许用户在设置里调整）；无记录则用默认表。
  ///
  /// 🔴 老数据补齐（2026-11-01）：历史版本的默认表只有 **11 块**，用户点过
  ///    「调整上课时间」并保存后，SharedPreferences 里存下的也是 11 块。
  ///    若直接拿它覆盖默认表，第 12 节会继续被网格的
  ///    `blocks.indexWhere((b) => b.start == course.startSlot) == -1` 静默跳过，
  ///    表现为「第 12 节的课存进去了但课表上看不见」—— 只补默认值修不好老用户。
  ///
  ///    这里改成**以默认表为骨架**：按 `start` 用已存数据的时刻覆盖骨架，
  ///    骨架里多出来的节次保留默认时刻；已存数据里默认表没有的额外块追加在后。
  ///    合并结果比原数据多时写回一次，之后不再重复合并。
  Future<void> _loadTimeBlocks() async {
    final saved = await CourseStorage.loadTimeBlocks();
    if (!mounted) return;
    if (saved == null || saved.isEmpty) return;

    final merged = mergeCourseBlocks(saved);

    setState(() => _blocks = merged);
    if (merged.length != saved.length) {
      unawaited(CourseStorage.saveTimeBlocks(
        merged.map((b) => b.toJson()).toList(),
      ));
    }
  }

  Future<void> _loadSemesterStart() async {
    final s = await CourseStorage.loadSemesterStart();
    if (!mounted) return;
    setState(() {
      _semesterStart = s;
      _selectedWeek = CourseStorage.teachingWeek(
          widget.initialDate ?? DateTime.now(), _effectiveStart);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = (_selectedWeek - 1)
          .clamp(0, CourseStorage.weekPageCount(_todayWeekday) - 1);
      if (_pageController.hasClients &&
          _pageController.page?.round() != target) {
        _pageController.jumpToPage(target);
      }
    });
  }

  Future<void> _changeSemesterStart(DateTime date) async {
    // 对齐到周一：教学周以周一为界，否则日期列错位（9.7 bug 修复）
    final aligned = CourseStorage.mondayOf(date);
    // byUser: true —— 用户亲手定的。既不再提醒，也不会被后续自动同步覆盖
    // （见 CourseStorage.loadSemesterStartConfirmed / shouldAdoptSemesterStart）。
    await CourseStorage.saveSemesterStart(aligned, byUser: true);
    if (!mounted) return;
    setState(() {
      _semesterStart = aligned;
      _selectedWeek =
          CourseStorage.teachingWeek(DateTime.now(), _effectiveStart);
    });
    // 改开学日期后同步 PageView 定位
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = (_selectedWeek - 1)
          .clamp(0, CourseStorage.weekPageCount(_todayWeekday) - 1);
      if (_pageController.hasClients &&
          _pageController.page?.round() != target) {
        _pageController.jumpToPage(target);
      }
    });
    // 开学日变更后同步推送快照
    CourseReminderService.rescheduleAll(); // v2.2.21 开学日影响教学周→重排上课提醒
  }

  @override
  void dispose() {
    ExamStorage.revision.removeListener(_reloadExams);
    _unsubEntered?.call();
    _pageController.dispose();
    super.dispose();
  }

  /// 读取课表设置（网格线 / 非本周课程 / 背景图 / 进入 App 自动更新课表）。
  Future<void> _loadDisplaySettings() async {
    final tableId = _activeTableId;
    final s = tableId.isEmpty
        ? await CourseStorage.loadDisplaySettings()
        : await CourseStorage.loadDisplayForTable(tableId);
    if (!mounted || tableId != _activeTableId) return;
    // v1.3.0：缓存同步统一走 CourseStorage.applyDisplayToCache
    // （课表设置页改滑杆时也调它，共用一份映射，防止两边口径漂移）。
    CourseStorage.applyDisplayToCache(s);
    setState(() {}); // 触发重建，让网格按新设置重绘
  }

  /// 右上角「导入」：先问用哪种方式，再分派。
  ///
  /// v1.0.9：原来的按钮是「刷新」（只有教务抓取一条路）。用户反馈
  /// 「只有一个刷新按钮，我需要把它改成导入按钮，点开有多种方式」。
  Future<void> _showImportSheet() async {
    if (_syncing) return;
    final choice = await showDialog<_ImportChoice>(
      context: context,
      // 导入面板是选择器：点外面关掉会让人以为「什么都没发生」。
      barrierDismissible: false,
      builder: (_) => _CourseImportSheet(
        tableName: _tableName,
        courseCount: _courses.length,
      ),
    );
    if (choice == null || !mounted) return;

    switch (choice.action) {
      case _ImportAction.campus:
        await _syncNow();
      case _ImportAction.pdf:
        await _importFromPdf(choice.courses ?? const <Course>[]);
      case _ImportAction.lab:
        await _importLabs();
      case _ImportAction.image:
        await _importFromImage();
      case _ImportAction.clearCurrent:
        await _clearCurrentTable();
      case _ImportAction.bundle:
        await _importBundle();
      case _ImportAction.timetable:
        await _openTimetableLibrary();
    }
  }

  /// 去「锡院在线课表」检索并导入同学们上传的班级课表。
  ///
  /// 这里**不在本页做任何写入**：选版本、看差异、覆盖确认都在那边完成。
  /// 回来只需要刷新一下 —— 导入成功会切表，本页的课程列表必须跟着变，
  /// 否则用户会看到「导完了但课表还是旧的」。
  Future<void> _openTimetableLibrary() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const TimetableSearchPage()),
    );
    // 不做「有没有导入」的判断：那边可能导入、也可能只是看了一眼。
    // 无论如何回来自检一次 —— 读本机存储很便宜，而漏刷的代价是
    // 用户看着旧课表以为导入失败，然后重新导一遍。
    if (mounted) await _load();
  }

  /// 导入掌上锡院自己导出的方案文件（课表 / 外观 / 两者）。
  ///
  /// 用户 m06905 第 2 条：「在课表页的导入课表功能中新增导入掌上锡院专属方案，
  /// 点击后弹出三种导入方式（居中新盒子）」。
  ///
  /// 三种方式的区别是**副作用范围**，不是文件格式（三者在磁盘上都是 JSON）：
  /// - 课程方案：只写课表。适合换手机后先把课排好。
  /// - 外观方案：只改配色与显示设置。适合「我只喜欢你那套配色」。
  ///   这条绝不能碰课表 —— 对方可能已经排好了自己的课。
  /// - 整体方案：课表 + 外观 + 已存外观方案。
  Future<void> _importBundle() async {
    if (_syncing) return;
    final kind = await showDialog<_BundleImportKind>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _BundleImportSheet(),
    );
    if (kind == null || !mounted) return;

    setState(() => _syncing = true);
    try {
      switch (kind) {
        case _BundleImportKind.tables:
          final n = await CourseTransferService.importTables();
          if (!mounted) return;
          if (n <= 0) return;
          await _load();
          if (!mounted) return;
          _toast(S.trArgs('已导入 {n} 份课表', {'n': n}));
        case _BundleImportKind.appearance:
          final n = await CourseTransferService.importAppearance();
          if (!mounted) return;
          await _loadDisplaySettings();
          if (!mounted) return;
          _toast(S.trArgs('已导入外观设置（{n} 项）', {'n': n}));
        case _BundleImportKind.all:
          final r = await CourseTransferService.importBundle();
          if (!mounted) return;
          if (r.tables <= 0 && !r.appearance) return;
          if (r.tables > 0) await _load();
          if (!mounted) return;
          await _loadDisplaySettings();
          if (!mounted) return;
          _toast(r.tables <= 0
              ? S.tr('已导入外观设置')
              : (r.appearance
                  ? S.trArgs('已导入 {n} 份课表与外观设置', {'n': r.tables})
                  : S.trArgs('已导入 {n} 份课表（文件里没有外观设置）', {'n': r.tables})));
      }
    } catch (err) {
      // CourseTransferException 自带可读文案（「不是掌上锡院的方案文件」等），
      // 直接摊给用户；其他异常也只说一句，不打堆栈到界面上。
      debugPrint('[import bundle] 失败: $err');
      if (!mounted) return;
      _toast('$err'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  /// 把 PDF 解析出的课程导入当前课表。
  ///
  /// 语义是**替换**：PDF 里就是这份课表的全部内容，合并会让上一次导入的
  /// 旧课留在原地（用户报告过「导入后课变多了一倍」这类问题）。
  /// 所以先让用户确认「会覆盖 M 门现有课程」。
  Future<void> _importFromPdf(List<Course> courses) async {
    if (courses.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.tr('导入 PDF 课表'),
            style: const TextStyle(fontSize: AppTheme.fontTitle)),
        content: Text(
          _courses.isEmpty
              ? S.trArgs('解析到 {n} 门课，将写入「{name}」。',
                  {'n': courses.length, 'name': _tableName})
              : S.trArgs('解析到 {n} 门课。\n「{name}」当前的 {m} 门课会被替换掉。', {
                  'n': courses.length,
                  'name': _tableName,
                  'm': _courses.length,
                }),
          style: const TextStyle(fontSize: AppTheme.fontBody),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(S.tr('取消'), style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(S.tr('导入'),
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _syncing = true);
    try {
      await ref.read(courseProvider.notifier).replaceAll(courses);
      await _load();
      if (!mounted) return;
      // 小组件与上课提醒不认 provider，替换后要主动推一次。
      unawaited(WidgetSyncService.syncTodayCourses());
      unawaited(CourseReminderService.rescheduleAll());
      _toast(S.trArgs('已从 PDF 导入 {n} 门课', {'n': courses.length}));
    } catch (e) {
      // 🔴 原来只有 finally：写盘失败（SharedPreferences 抛异常 / 磁盘满）时
      // 异常会穿到 Flutter 的 zone 里，release 下用户既看不到错误也看不到
      // 「已导入」的 toast，弹窗关闭、一切都像没发生。
      // 这里必须把内存态拉回磁盘真相，避免界面显示成功而重启后消失。
      debugPrint('[import] PDF 导入失败: $e');
      if (mounted) {
        _toast(S.trArgs('导入失败：{e}', {'e': '$e'}));
        await _load();
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  /// 实验课导入。
  ///
  /// 🔴 这条链路的**已知不确定点**：实验管理系统（sygl.cwxu.edu.cn）的 asmx
  ///   接口在浏览器外一律拿不到（未登录 401、带 kzJson 的请求体被服务端回 404），
  ///   所以 [SyglClient] 里那套「读菜单 → 找实验栏目 → 解析页面」是尽力而为：
  ///   登录本身是确定能通（CAS 票据换 ASP.NET 会话，已实测 302→CAS 正确），
  ///   但拿到会话后能读出什么，只能在真机上第一次跑才知道。
  ///   所以这里必须**把探测结果原样摊给用户**（解析到几条、站点回了什么栏目），
  ///   而不是笼统报「导入成功」或「失败了」。
  Future<void> _importLabs() async {
    setState(() => _syncing = true);
    try {
      final result = await ApiService.fetchLabs();
      if (!mounted) return;

      final scheduled = [
        for (final lab in result.labs)
          if (lab.hasSchedule) lab,
      ];
      if (scheduled.isEmpty) {
        await _showLabEmpty(result);
        return;
      }

      // 实验室 → 标准教室（楼栋+房号）。对照表没命中 / 没房号的保持原值；
      // 换算后用户仍可在候选卡片上点教室按钮改成任意值。
      try {
        final resolver = await LabRoomResolver.instance();
        for (var i = 0; i < scheduled.length; i++) {
          scheduled[i] = _withStandardClassroom(scheduled[i], resolver);
        }
      } catch (e) {
        debugPrint('[lab import] 实验室对照表加载失败: $e');
      }
      if (!mounted) return;

      final picked = await showDialog<List<SyglLab>>(
        context: context,
        builder: (ctx) => _LabImportDialog(labs: scheduled),
      );
      if (picked == null || picked.isEmpty || !mounted) return;
      if (mounted) setState(() => _syncing = true);

      // 🔴 实验课是**补充**，不是替换：走 replaceAll 会把用户原有的普通课
      //    整份清掉（这一条踩过一次）。按 id 去重后做并集。
      final existing = List<Course>.of(_courses);
      final byId = <String, Course>{for (final c in existing) c.id: c};
      final incoming = [for (final lab in picked) _labToCourse(lab)];
      final incomingIds = {for (final c in incoming) c.id};
      var added = 0;
      var updated = 0;
      var removed = 0;

      // 实验课弹窗按课程+班级+学年/学期分组；同一组全部选中时，把上一轮
      // 导入后已不存在的时间段（含旧版不稳定 id）清掉，避免重复课程。
      final allBase = <String, int>{};
      for (final lab in scheduled) {
        final base = _courseBase(
            lab.name, lab.className, lab.academicYear, lab.academicTerm);
        allBase[base] = (allBase[base] ?? 0) + 1;
      }
      final pickedBase = <String, int>{};
      for (final lab in picked) {
        final base = _courseBase(
            lab.name, lab.className, lab.academicYear, lab.academicTerm);
        pickedBase[base] = (pickedBase[base] ?? 0) + 1;
      }
      existing.removeWhere((old) {
        if (old.source != CourseSource.imported || !old.id.startsWith('lab_')) {
          return false;
        }
        final base = _courseBase(
            old.name, old.className, old.academicYear, old.academicTerm);
        final complete =
            allBase[base] != null && pickedBase[base] == allBase[base];
        if (!complete || incomingIds.contains(old.id)) return false;
        removed++;
        byId.remove(old.id);
        return true;
      });

      for (final c in incoming) {
        final old = byId[c.id];
        if (old != null) {
          // 同一实验（sourcePlace 稳定）再次导入时同步最新字段；id 不再
          // 包含周次/时间/结束节/教室，系统修正周次或用户改教室都不会
          // 生成第二条重复课程。
          final source = c.sourcePlace;
          final changed = old.name != c.name ||
              old.teacher != c.teacher ||
              old.classroom != c.classroom ||
              old.academicYear != c.academicYear ||
              old.academicTerm != c.academicTerm ||
              old.className != c.className ||
              old.weekday != c.weekday ||
              old.startSlot != c.startSlot ||
              old.endSlot != c.endSlot ||
              old.weeks != c.weeks;
          if (source.isNotEmpty && old.sourcePlace == source && changed) {
            byId[c.id] = old.copyWith(
              name: c.name,
              teacher: c.teacher,
              classroom: c.classroom,
              className: c.className,
              academicYear: c.academicYear,
              academicTerm: c.academicTerm,
              weekday: c.weekday,
              startSlot: c.startSlot,
              endSlot: c.endSlot,
              weeks: c.weeks,
              sourcePlace: source,
            );
            updated++;
          }
          continue;
        }
        byId[c.id] = c;
        added++;
      }
      if (added == 0 && updated == 0 && removed == 0) {
        _toast(S.tr('选中的实验课都已在课表里，无需重复导入'));
        return;
      }
      await ref.read(courseProvider.notifier).replaceAll(byId.values.toList());
      await _load();
      if (!mounted) return;
      unawaited(WidgetSyncService.syncTodayCourses());
      unawaited(CourseReminderService.rescheduleAll());
      final parts = <String>[
        if (added > 0) S.trArgs('已添加 {n} 门实验课', {'n': added}),
        if (updated > 0) S.trArgs('已更新 {n} 门实验课的教室', {'n': updated}),
        if (removed > 0) S.trArgs('已清理 {n} 门已移除的实验课', {'n': removed}),
      ];
      _toast(S.trArgs('{parts}，原有课程保留', {'parts': parts.join('，')}));
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: context.cardColor,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            side: BorderSide(color: AppTheme.cardStrokeColor(context.isDark)),
          ),
          title: Row(
            children: [
              Icon(Icons.info_outline_rounded,
                  color: context.actionColor, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(S.tr('导入成功'),
                    style: TextStyle(fontSize: AppTheme.fontTitle)),
              ),
              IconButton(
                tooltip: S.tr('关闭'),
                onPressed: () => Navigator.of(ctx).pop(),
                icon: Icon(Icons.close_rounded,
                    size: 20, color: context.textTertiary),
              ),
            ],
          ),
          content: Text(
            S.tr('实验课程由实验室管理系统拉取，需手动校对准确性。'),
            style: TextStyle(fontSize: AppTheme.fontBody),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(S.tr('知道了')),
            ),
          ],
        ),
      );
    } on CampusException catch (e) {
      if (mounted) _toast(e.message);
    } catch (_) {
      if (mounted) {
        _toast(S.tr('暂时读不到实验安排，请检查网络后重试；仍不行请重新登录'));
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  /// 图片识别导入（T3）：选一张课表截图 → 服务端识别并直接返回字段 →
  /// 勾选/编辑候选 → 并集加入。
  ///
  /// 与实验课一样是**补充**：按 id 去重后并入当前课表，不替换原有课程。
  Future<void> _importFromImage() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    // OCR 走服务端识别，正常要几秒（上传 + 识别 + 解析），光靠顶栏图标转圈
    // 用户很容易以为点了没反应，所以识别期间盖一个明确的等待弹窗。
    var busyShown = false;
    void closeBusy() {
      if (!busyShown) return;
      busyShown = false;
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    }

    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;

      final bytes = await picked.readAsBytes();
      if (!mounted) return;

      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const _OcrBusyDialog(),
      );
      busyShown = true;

      // 压缩与上传都在 recognizeImageBytes 里完成，这里只把原图读成字节
      final recognition = await recognizeImageBytes(
        bytes,
        filename: picked.name,
      );
      closeBusy();
      if (!mounted) return;
      if (!recognition.supported) {
        _toast(recognition.message ?? S.tr('当前环境暂不支持图片识别'));
        return;
      }
      if (recognition.courses.isEmpty) {
        _toast(recognition.message ?? S.tr('未从图片里识别出课程'));
        return;
      }

      final pickedCourses = await showDialog<List<RecognizedCourse>>(
        context: context,
        builder: (ctx) => ImageImportDialog(
          courses: recognition.courses,
          autoConverted: recognition.autoConverted,
        ),
      );
      if (pickedCourses == null || pickedCourses.isEmpty || !mounted) return;

      final existing = List<Course>.of(_courses);
      final byId = <String, Course>{for (final c in existing) c.id: c};
      var added = 0;
      var skipped = 0;
      var replaced = 0;
      final candidates = <Course>[];
      for (final rc in pickedCourses) {
        final c = rc.toCourse();
        if (c == null) {
          // 理论上 UI 已拦住不完整候选；这里再兜一层，防止旧调用/测试把
          // 未知星期/节次的候选带进来。
          skipped++;
          continue;
        }
        candidates.add(c);
      }
      final candidateIds = {for (final c in candidates) c.id};

      // 同一门课（名称+班级+学年+学期）的候选全部被选中时，把上一轮 OCR
      // 留下、但本次已不存在的旧排课删掉；只选了一部分则不动，避免误删。
      final baseAll = <String, int>{};
      for (final c in recognition.courses) {
        if (!c.isReadyToImport) continue;
        final base =
            _courseBase(c.name, c.className, c.academicYear, c.academicTerm);
        baseAll[base] = (baseAll[base] ?? 0) + 1;
      }
      final basePicked = <String, int>{};
      for (final c in candidates) {
        final base =
            _courseBase(c.name, c.className, c.academicYear, c.academicTerm);
        basePicked[base] = (basePicked[base] ?? 0) + 1;
      }
      existing.removeWhere((old) {
        if (old.source != CourseSource.imported || !old.id.startsWith('ocr_')) {
          return false;
        }
        final base = _courseBase(
            old.name, old.className, old.academicYear, old.academicTerm);
        final complete =
            baseAll[base] != null && basePicked[base] == baseAll[base];
        if (!complete || candidateIds.contains(old.id)) return false;
        replaced++;
        byId.remove(old.id);
        return true;
      });

      for (final c in candidates) {
        if (byId.containsKey(c.id)) continue;
        byId[c.id] = c;
        added++;
      }
      if (added == 0 && replaced == 0) {
        _toast(skipped > 0
            ? S.trArgs('有 {n} 门课程缺少星期/节次/周次，请编辑补全后再导入', {'n': skipped})
            : S.tr('选中的课程都已在课表里，无需重复导入'));
        return;
      }
      await ref.read(courseProvider.notifier).replaceAll(byId.values.toList());
      await _load();
      if (!mounted) return;
      unawaited(WidgetSyncService.syncTodayCourses());
      unawaited(CourseReminderService.rescheduleAll());
      final updatedPart =
          replaced > 0 ? S.trArgs('、更新 {n} 门', {'n': replaced}) : '';
      _toast(skipped > 0
          ? S.trArgs('已添加 {a} 门课程{u}，另有 {s} 门因时间不完整未导入；原有课程保留',
              {'a': added, 'u': updatedPart, 's': skipped})
          : S.trArgs('已添加 {a} 门课程{u}，原有课程保留', {'a': added, 'u': updatedPart}));
    } catch (e) {
      debugPrint('[import] 图片识别失败: $e');
      if (mounted) {
        _toast(S.tr('图片识别失败，请换一张更清晰的截图'));
        await _load();
      }
    } finally {
      closeBusy();
      if (mounted) setState(() => _syncing = false);
    }
  }

  /// 没解析出可排课的实验时，把**站点真实回什么**摊出来。
  ///
  /// 这是整条实验课链路唯一能让用户（和我）定位问题的地方：
  /// 如果 `menuDump` 里根本没有「实验」栏目，说明接口层根本没打通；
  /// 如果有栏目但 0 条，说明解析规则要按真实页面重写。
  Future<void> _showLabEmpty(SyglLabFetchResult result) async {
    final dump = result.menuDump.isEmpty
        ? S.tr('（站点没有返回任何栏目）')
        : result.menuDump
            .split('\n')
            .where((s) => s.trim().isNotEmpty)
            .take(12)
            .join('\n');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.cardColor,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          side: BorderSide(color: AppTheme.cardStrokeColor(context.isDark)),
        ),
        title: Row(
          children: [
            Icon(Icons.science_rounded, color: context.actionColor, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(S.tr('没有读到实验安排'),
                  style: TextStyle(fontSize: AppTheme.fontTitle)),
            ),
            IconButton(
              tooltip: S.tr('关闭'),
              onPressed: () => Navigator.of(ctx).pop(),
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                result.note.isEmpty
                    ? S.tr('实验管理系统登录成功，但没有解析出可排进课表的实验。')
                    : result.note,
                style: const TextStyle(fontSize: AppTheme.fontBody),
              ),
              const SizedBox(height: 12),
              Text(S.tr('站点返回的栏目（用于排查，不影响你的课表）：'),
                  style: TextStyle(
                      fontSize: AppTheme.fontSmall,
                      color: context.textTertiary)),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: context.subtleFill,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                child: Text(
                  dump,
                  style: const TextStyle(
                      fontSize: AppTheme.fontCaption,
                      fontFamily: 'monospace',
                      height: 1.45),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              if (mounted) _importLabs();
            },
            child: Text(S.tr('重试')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(S.tr('知道了')),
          ),
        ],
      ),
    );
  }

  /// 按实验室对照表把 [SyglLab.place] 换成人能找的「楼栋+房号」。
  ///
  /// 同时记下原始值：`sourcePlace` 只用于去重签名，保证换算前后 id 不变。
  SyglLab _withStandardClassroom(
    SyglLab lab,
    LabRoomResolver resolver,
  ) {
    final source = lab.sourcePlace.isNotEmpty ? lab.sourcePlace : lab.place;
    final res = resolver.resolvePlace(lab.place);
    return lab.copyWith(sourcePlace: source, place: res.value);
  }

  /// [SyglLab] → [Course]。
  ///
  /// `id` 里带 `lab_` 前缀，`source` 标 [CourseSource.imported]：
  /// 教务同步（`mergeServerCoursesInto`）只替换 `source == server` 的课，
  /// 标 server 会让老师下次登录时把这批实验课当「上一轮的教务课」删掉。
  /// 重复导入靠 id 去重（教室、节次、周次都并入签名：用户统一改教室后
  /// place 变了，id 也要跟着变，否则按 id 去重会把改过的那条吞掉）。
  Course _labToCourse(SyglLab lab) {
    // 空周次交给 Course 表示为「全部周」；不要在这里硬写成 1-20 周，
    // 否则用户会以为实验只在 1-20 周上课。
    final weeks = lab.weeks;
    // 稳定导入键：只放不会因系统修正而变化的身份字段。
    // weeks/时间/结束节/教室都不进签名——它们变了应该更新同一条课程，
    // 而不是新增一条；sourcePlace 是实验系统原名，改标准教室也不变。
    final source = lab.sourcePlace.isNotEmpty ? lab.sourcePlace : lab.place;
    final signature = '${lab.name}|${lab.className}|${lab.academicYear}|'
        '${lab.academicTerm}|${lab.weekday}|${lab.startSlot}|$source';
    return Course(
      id: 'lab_${_stableTextHash(signature)}',
      name: lab.name,
      teacher: lab.teacher,
      classroom: lab.place,
      className: lab.className,
      academicYear: lab.academicYear,
      academicTerm: lab.academicTerm,
      sourcePlace: source,
      weekday: lab.weekday,
      startSlot: lab.startSlot,
      // 结束节缺失时按 1 节处理：宁可画一格，也不要整门课从网格上消失
      // （`hasSchedule` 已保证 startSlot 在 1..12，这里再兜一层）。
      endSlot: lab.safeEndSlot,
      weeks: weeks,
      colorValue: 0xFF8B5CF6,
      source: CourseSource.imported,
    );
  }

  /// 清空当前这份课表的全部课程（导入前的归零）。
  Future<void> _clearCurrentTable() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.tr('清空当前课表'),
            style: TextStyle(fontSize: AppTheme.fontTitle)),
        content: Text(
            S.trArgs('「{name}」的 {n} 门课程将被删除，无法恢复。',
                {'name': _tableName, 'n': _courses.length}),
            style: const TextStyle(fontSize: AppTheme.fontBody)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(S.tr('取消'), style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(S.tr('清空'),
                style: TextStyle(
                    fontWeight: FontWeight.w600, color: Color(0xFFE24B4A))),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await ref.read(courseProvider.notifier).clear();
    await _load();
    if (!mounted) return;
    unawaited(WidgetSyncService.syncTodayCourses());
    unawaited(CourseReminderService.rescheduleAll());
    _toast(S.trArgs('已清空「{name}」', {'name': _tableName}));
  }

  /// 手动同步课表（右上角刷新键）。
  ///
  /// 和自动同步走**同一条** [CourseSyncService.sync]，只是这里要说话：
  /// 转圈 + 一句结果提示。自动同步那两处是静默的（用户没主动要求，不该被打扰）。
  /// [promptConflicts] = false：同步完**不弹**冲突弹窗。
  /// 只给「都保留全部」触发的**恢复同步**用 —— 用户刚刚明确表示"全都保留"，
  /// 恢复回来的课当然也算保留，再弹一次弹窗纯属骚扰。
  Future<void> _syncNow({bool promptConflicts = true}) async {
    if (_syncing) return;
    setState(() => _syncing = true);
    final r = await CourseSyncService.sync(
        ProviderScope.containerOf(context, listen: false));
    unawaited(ExamSync.refresh(force: true));
    if (!mounted) return;
    setState(() => _syncing = false);
    // 只提示，不 setState 课表：课程列表由 `ref.listen(courseProvider)` 统一镜像，
    // 免得这里和监听器各写一份、日后口径不一致。
    _toast(r.message);
    // 2026-10-13（任务三）：同步后若有冲突就提示 ——
    //   · 教务课表**自己内部**撞车（如某晚两门课重叠）：只提示；
    //   · 与**本地手动课**冲突：给三个选项。
    if (promptConflicts && r.hasAnyConflict && mounted) {
      await _resolveConflicts(_conflictGroups(r.conflicts, r.selfConflicts));
    }
  }

  /// 进课表时**自动提示一次**教务课表的内部冲突（2026-10-13）。
  ///
  /// 为什么要有这个：自动更新现在默认关，用户可能很久不手动刷新 ——
  /// 那些"教务早就排重了"的课表就永远看不到提示。这里在页面拿到课程后兜一次。
  ///
  /// 🔴 2026-10-16：去重粒度从「每会话一次」改成「**每组冲突只弹一次**」。
  ///    原来选「都保留」不删课 = 冲突依然在 ⇒ 每次重进课表页又弹一遍（用户报告
  ///    「重新进入课表页面又会触发冲突提醒，影响体验」）。现在用户处理过的冲突组
  ///    会记进已确认表，之后不再自动弹（冲突格上的轮播/圆点标记照旧可见，
  ///    用户仍可点开处理）。
  Future<void> _maybeWarnSelfConflicts() async {
    if (_warnedSelfConflict || _courses.isEmpty) return;
    final serverCourses =
        _courses.where((c) => c.source == CourseSource.server).toList();
    if (serverCourses.isEmpty) return;
    final self = CourseStorage.detectSelfConflicts(serverCourses);
    if (self.isEmpty) return;
    final acked = (await StorageService.loadAcknowledgedConflicts()).toSet();
    if (!mounted) return;
    final pending = self
        .where((c) => !acked.contains(
            CourseStorage.conflictGroupKey(<Course>[c.server, c.local])))
        .toList();
    if (pending.isEmpty || !_canPrompt) return;
    _warnedSelfConflict = true;
    await _resolveConflicts(
        pending.map((pair) => <Course>[pair.server, pair.local]).toList());
  }

  /// 把两类冲突（教务 vs 手动 / 教务内部撞车）转成统一的「冲突组」列表。
  List<List<Course>> _conflictGroups(
      List<CourseConflict> cross, List<CourseConflict> self) {
    final groups = <List<Course>>[];
    for (final c in cross) {
      groups.add(<Course>[c.server, c.local]);
    }
    for (final c in self) {
      groups.add(<Course>[c.server, c.local]);
    }
    return groups;
  }

  /// 冲突解决弹窗（v1.6.0 重做）—— 两类冲突统一处理：
  /// 每组（一个冲突时段）列出涉及的多门课程，用户**逐组选择保留哪一门**
  /// （默认第一门；也可选「都保留」）。被删掉的教务课会记入忽略名单，
  /// 下次同步不再下发（否则教务一同步它们又回来）。
  ///
  /// 「都保留全部」= 我全都要：**除了这次不删，还会清空忽略名单并重新同步一次**，
  /// 把此前被忽略的课一并恢复（2026-10-16 修复，见下方分支里的说明）。
  ///
  /// 触发场景：① 手动同步后（教务内部撞车 / 教务 vs 手动）② 进课表页兜一次
  /// ③ 用户直接点课表上的冲突格。
  Future<void> _resolveConflicts(List<List<Course>> groups,
      {int? forWeek}) async {
    final activeWeek = forWeek ?? _selectedWeek;
    if (groups.isEmpty || !mounted) return;
    final activeId = await CourseStorage.activeTableId();
    if (!mounted) return;

    // 每组的选择：null = 都保留；否则为保留的课程下标。
    //
    // 🔴 2026-10-16：默认值从「0 = 保留第一门」改成 **null = 都保留**。
    //    用户报告「在已有课程的基础上刷新，虽然提示了冲突，但还是自动忽略了一节」——
    //    默认预选第一门时，直接点确定就等于把其余门删掉，看起来就是「自动忽略」。
    //    改成默认都保留后，**必须显式选中某一门**才会删。
    final picked = List<int?>.filled(groups.length, null);
    bool? ok;
    _conflictOpen = true;
    try {
      ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (ctx, setModal) {
          // 汇总信息与快捷操作都从当前选择实时算出来（setModal 会重建）。
          final uniqueIds = <String>{};
          var pendingDelete = 0;
          for (int g = 0; g < groups.length; g++) {
            uniqueIds.addAll(groups[g].map((c) => c.id));
            final keep = picked[g];
            if (keep != null) pendingDelete += groups[g].length - 1;
          }
          final weekFirstGroups = groups
              .where((grp) =>
                  grp.where((c) => c.isActiveOnWeek(activeWeek)).length == 1)
              .length;
          return AlertDialog(
            backgroundColor: context.cardColor,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              side: BorderSide(color: AppTheme.cardStrokeColor(context.isDark)),
            ),
            titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            contentPadding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            actionsPadding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            title: Row(
              children: [
                Icon(Icons.call_split_rounded,
                    size: 20, color: context.actionColor),
                const SizedBox(width: 8),
                Text(S.tr('时间冲突'),
                    style: TextStyle(
                        fontSize: AppTheme.fontTitle,
                        fontWeight: FontWeight.bold)),
                const Spacer(),
                if (groups.length > 1)
                  Text(S.trArgs('{n} 处', {'n': groups.length}),
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          color: context.textTertiary)),
              ],
            ),
            content: SizedBox(
              // 340 太窄：课程名 + 来源标签 + 选中勾挤在一行必然省略。
              // 按屏幕宽度自适应，上限 420（再宽在平板上会显得空旷）。
              width:
                  (MediaQuery.of(context).size.width - 96).clamp(280.0, 420.0),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(S.tr('同一时段有多门课。点一门＝保留它并移除其余，什么都不点＝全部保留。'),
                        style: TextStyle(
                            fontSize: AppTheme.fontSmall,
                            height: 1.5,
                            color: context.textTertiary)),
                    const SizedBox(height: 10),
                    Text(
                        S.trArgs('{g} 组冲突 · 共 {u} 门课程{del}', {
                          'g': groups.length,
                          'u': uniqueIds.length,
                          'del': pendingDelete > 0
                              ? S.trArgs(' · 将删除 {n} 门', {'n': pendingDelete})
                              : '',
                        }),
                        style: TextStyle(
                            fontSize: AppTheme.fontSmall,
                            fontWeight: FontWeight.w600,
                            color: context.textSecondary)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 6, children: [
                      _conflictQuickAction(
                        icon: Icons.done_all_rounded,
                        label: S.tr('全部保留'),
                        onTap: () => setModal(() {
                          for (int g = 0; g < groups.length; g++) {
                            picked[g] = null;
                          }
                        }),
                      ),
                      _conflictQuickAction(
                        icon: Icons.event_available_rounded,
                        label: weekFirstGroups > 0
                            ? S.trArgs('本周优先（{n} 组）', {'n': weekFirstGroups})
                            : S.tr('本周优先'),
                        onTap: weekFirstGroups == 0
                            ? null
                            : () => setModal(() {
                                  for (int g = 0; g < groups.length; g++) {
                                    final active = <int>[
                                      for (int i = 0; i < groups[g].length; i++)
                                        if (groups[g][i]
                                            .isActiveOnWeek(activeWeek))
                                          i,
                                    ];
                                    if (active.length == 1) {
                                      picked[g] = active.first;
                                    }
                                  }
                                }),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    for (int g = 0; g < groups.length; g++) ...[
                      if (g > 0) const Divider(height: 26),
                      _conflictGroup(g, groups[g], picked[g], activeWeek,
                          (v) => setModal(() => picked[g] = v)),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: Text(S.tr('取消'),
                    style: TextStyle(color: context.textSecondary)),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(76, 40),
                ),
                child: Text(pendingDelete > 0
                    ? S.trArgs('确定 · 删除 {n} 门', {'n': pendingDelete})
                    : S.tr('确定')),
              ),
            ],
          );
        }),
      );
    } finally {
      _conflictOpen = false;
    }
    if (!mounted) return;
    // 🔴 2026-10-16：不论用户怎么选（删掉某几门 / 都保留 / 直接关掉弹窗），
    //    这组冲突都算「已经处理过」—— 记下来，之后进课表页不再自动重复提醒。
    await _ackConflicts(groups);
    if (ok != true) {
      // 「都保留全部」只对**本次弹窗里这几组**生效：
      // 以前这里会调 _keepEverythingAndRestoreIgnored()，它会清空整张忽略名单，
      // 导致「处理完 A 组后再打开 B 组点确定」把 A 组删掉的课全部恢复
      // （用户报告：再次点击未选择的冲突课程会重置全部冲突状态）。
      // 全局恢复仍可在「设置 → 已忽略的冲突课程」里手动做。
      _toast(S.tr('已保留本次冲突的课程'));
      return;
    }
    // 应用选择：删掉每组里未被选中的；被删的教务课进忽略名单（防同步复活）
    final toDelete = <Course>[];
    final dropped = <String>[];
    for (int g = 0; g < groups.length; g++) {
      final keep = picked[g];
      if (keep == null) continue; // 该组保持「都保留」
      final group = groups[g];
      for (int i = 0; i < group.length; i++) {
        if (i == keep) continue;
        toDelete.add(group[i]);
        if (group[i].source == CourseSource.server) {
          dropped.add(CourseStorage.courseConflictKey(group[i]));
        }
      }
    }
    if (toDelete.isEmpty) {
      // 本次一组都没改（都停在「都保留」）→ 不动任何历史忽略记录。
      // 这里以前也会恢复全部忽略课程，等于把之前的处理结果一起推翻。
      _toast(S.tr('已保留本次冲突的课程'));
      return;
    }
    await ref
        .read(courseProvider.notifier)
        .removeManyFrom(activeId, toDelete.map((c) => c.id));
    if (dropped.isNotEmpty) {
      final keys = await StorageService.loadDroppedCourseKeys();
      await StorageService.saveDroppedCourseKeys(<String>[...keys, ...dropped]);
    }
    if (!mounted) return;
    _toast(S.trArgs('已删除 {n} 门冲突课程', {'n': toDelete.length}));
  }

  /// 记下「这些冲突组用户已经处理过」→ 进课表页不再自动重复提醒。
  ///
  /// 为什么要记：「都保留」不删课 ⇒ 冲突依然存在，若只按"有没有冲突"判断，
  /// 就会每次进课表页都弹一遍（用户报告「重新进入课表页面又会触发冲突提醒」）。
  /// 冲突格上的轮播 / 圆点标记照旧可见，用户仍能点开重新处理。
  Future<void> _ackConflicts(List<List<Course>> groups) async {
    final saved = await StorageService.loadAcknowledgedConflicts();
    final merged = <String>{
      ...saved,
      ...groups.map(CourseStorage.conflictGroupKey),
    }.toList();
    await StorageService.saveAcknowledgedConflicts(merged);
  }

  /// 「我全都要」：不删任何课，并且把**此前进过忽略名单的课也恢复回来**。
  ///
  /// 为什么不能只是"这次不删"：被忽略的课在**每次同步**时都会被
  /// `CourseStorage.dropIgnored()` 静默滤掉，名单不清空它就永远回不来
  /// （2026-10-16 用户报告：刷新后提示了冲突，保留全部却仍少一门）。
  /// 所以这里要把名单清空，再同步一次把这些课带回课表。
  /// 单个冲突时段的选项组：课程 radio 列表 + 「都保留」。
  /// 冲突弹窗里的一行「可选卡片」。
  ///
  /// v1.0.9：原来是 [RadioListTile]（圆点 + 文字），在 340dp 宽的弹窗里课程名
  /// 被右侧「教务/手动」标签挤到省略号，点击热区也只有圆点附近。用户反馈
  /// 「冲突这部分 UI 优化一下」—— 改成整块卡片：左侧色条标识课程、选中态用
  /// 主题色描边 + 淡底、整行可点。
  Widget _conflictOption({
    required bool selected,
    required VoidCallback onTap,
    required Widget child,
  }) {
    final primary = context.actionColor;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
            decoration: BoxDecoration(
              color: selected
                  ? primary.withValues(alpha: 0.08)
                  : context.subtleFill,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(
                color: selected ? primary : context.borderColor,
                width: selected ? 1.4 : 1,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }

  /// 来源小标签（教务 / 导入 / 手动）。以前是裸文字，挤占课程名宽度；
  /// 现在收成一个带底色的胶囊，宽度固定、不与标题抢空间。
  ///
  /// 三态：教务同步来的、从 PDF / 实验课导入的、用户手加的 —— 冲突弹窗里
  /// 用户要靠这个决定「删哪一门」，两态会把「导入的」误显示成「手动」。
  Widget _sourceTag(CourseSource source) {
    final isServer = source == CourseSource.server;
    final color = isServer
        ? context.actionColor
        : (source == CourseSource.imported
            ? const Color(0xFF8B5CF6)
            : (Theme.of(context).brightness == Brightness.dark
                ? Colors.grey.shade400
                : const Color(0xFF6B7280)));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        switch (source) {
          CourseSource.server => S.tr('教务'),
          CourseSource.imported => S.tr('导入'),
          CourseSource.manual => S.tr('手动'),
        },
        style: TextStyle(
            fontSize: AppTheme.fontCaption, height: 1.1, color: color),
      ),
    );
  }

  /// 「非本周」小标签：冲突弹窗里标出本周并不上的那门课。
  Widget _weekTag() {
    final color = Theme.of(context).brightness == Brightness.dark
        ? Colors.grey.shade400
        : const Color(0xFF6B7280);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        S.tr('非本周'),
        style: TextStyle(
            fontSize: AppTheme.fontCaption, height: 1.1, color: color),
      ),
    );
  }

  /// 冲突弹窗顶部的快捷操作（全部保留 / 本周优先）。
  Widget _conflictQuickAction({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
  }) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 15),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        visualDensity: VisualDensity.compact,
        textStyle: const TextStyle(fontSize: AppTheme.fontSmall),
        foregroundColor: context.actionColor,
        side: BorderSide(color: context.borderColor),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusSm)),
      ),
    );
  }

  Widget _conflictGroup(int index, List<Course> group, int? keep,
      int activeWeek, ValueChanged<int?> onPick) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 组内各门课的节次可能不同（1-2 / 1-4 / 3-4），组头不能只写第一门
        // 的节次，否则用户会以为整组都是同一个长度。具体节次放到每张卡上。
        Text(S.trArgs('第 {i} 组 · {n} 门课', {'i': index + 1, 'n': group.length}),
            style: TextStyle(
                fontSize: AppTheme.fontSmall,
                fontWeight: FontWeight.w600,
                color: context.textSecondary)),
        const SizedBox(height: 6),
        for (int i = 0; i < group.length; i++)
          _conflictOption(
            selected: keep == i,
            // 再点一次已选中的那门 = 撤回选择（回到「都保留」）
            onTap: () => onPick(keep == i ? null : i),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 3,
                  // 色条高度跟这门课自己的节数走：1 节短、4 节长。
                  // 固定 30 会让 1 节课和 4 节课看起来一样长。
                  height: 18.0 +
                      (group[i].endSlot - group[i].startSlot + 1)
                              .clamp(1, 6)
                              .toDouble() *
                          6.0,
                  decoration: BoxDecoration(
                    // v1.6.9：色条跟随课节色块的色彩方案
                    color: courseColorFor(
                        group[i].colorValue, CourseStorage.schemeCache,
                        chalk: CourseStorage.chalkCardsCache),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        group[i].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppTheme.fontBody,
                          fontWeight:
                              keep == i ? FontWeight.w600 : FontWeight.w400,
                          color: keep == i
                              ? context.actionColor
                              : context.textPrimary,
                        ),
                      ),
                      if (group[i].className.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            group[i].className,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: AppTheme.fontCaption,
                                color: context.textTertiary),
                          ),
                        ),
                      // 每门课各自的节次：这是冲突弹窗里区分「1-2 节」和
                      // 「1-4 节」的关键，不能只放在组头。
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(
                          _slotLabel(group[i]),
                          style: TextStyle(
                              fontSize: AppTheme.fontCaption,
                              fontWeight: FontWeight.w500,
                              color: keep == i
                                  ? context.actionColor
                                  : context.textSecondary),
                        ),
                      ),
                      if (group[i].teacher.isNotEmpty ||
                          group[i].classroom.isNotEmpty) ...[
                        const SizedBox(height: 1),
                        Text(
                          [group[i].teacher, group[i].classroom]
                              .where((s) => s.isNotEmpty)
                              .join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: AppTheme.fontCaption,
                              color: context.textTertiary),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // 2026-11-04（m20950 #4）：非本周课现在也会出现在冲突格与
                // 这个弹窗里，必须明确标出来 —— 否则用户看到「周一到周三有
                // 两门课撞了」，删掉的其实是本周根本不上、只是被「显示非本周
                // 课程」开关画出来的那门。
                if (!group[i].isActiveOnWeek(activeWeek)) ...[
                  _weekTag(),
                  const SizedBox(width: 6),
                ],
                _sourceTag(group[i].source),
                if (keep == i) ...[
                  const SizedBox(width: 6),
                  Icon(Icons.check_circle_rounded,
                      size: 18, color: context.actionColor),
                ],
              ],
            ),
          ),
        _conflictOption(
          selected: keep == null,
          onTap: () => onPick(null),
          child: Row(
            children: [
              Icon(
                Icons.done_all_rounded,
                size: 16,
                color:
                    keep == null ? context.actionColor : context.textTertiary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  S.tr('都保留'),
                  style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    color: keep == null
                        ? context.actionColor
                        : context.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 打开「课表设置」页（v1.1.0：取代原来的「三个点」菜单）。
  ///
  /// 具体动作由本页回调转发；返回后**无条件重读显示设置**
  /// （pop(true) 之类的约定曾漏过，导致开关改完不生效）。
  Future<void> _openCourseSettings() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CourseTableSettingsPage(
        onAddCourse: () => showCourseFormSheet(
          context,
          onSave: _saveCourse,
          // 2026-11-04：表单页已自己弹过「删除课程？」确认框（先问再关页），
          // 这里直接执行，不能再问第二次 —— 否则点一次「删除」要确认两遍。
          onDelete: _deleteCourse,
        ),
        onEditTime: _showTimeEditDialog,
        onSyncTodos: () => _syncTodayCoursesToTodos(manual: true),
        onClearAll: _clearAll,
        onTablesChanged: () async {
          await ref.read(courseProvider.notifier).load();
          if (mounted) await _load();
        },
      ),
    ));
    await _loadDisplaySettings();
  }

  /// _load 的请求序号：只有最后一次的结果才允许落地。
  int _loadEpoch = 0;

  Future<void> _load() async {
    // 🔴 epoch 守卫：快速切表时多个 _load 并发在飞，
    //    **后发先至**会让旧结果覆盖新表（表名与课程来自不同快照）。
    //    只接受最新一次的结果。
    final epoch = ++_loadEpoch;
    // 🔴 同源快照：课程 / 全部课表 / 开学日一次读出。
    //    分别调 loadCourses + activeTable 会读两次存储，中间 activeId 变了
    //    → 顶栏写着 B 表名、格子画着 A 表课程。
    final snap = await CourseStorage.loadActiveSnapshot();
    final display = await CourseStorage.loadDisplayForTable(snap.active.id);
    if (!mounted || epoch != _loadEpoch) return;
    CourseStorage.applyDisplayToCache(display);

    // 🔴 2026-11-04 审查 P2：`_load` 更新了 `_semesterStart`，却**不重算
    //    `_selectedWeek`、也不 jumpToPage**。每份课表各有自己的
    //    `semesterStart`，切表路径（`_switchTable` 最后调 `_load()`）之后
    //    周次仍是旧表算出来的 → 用户切到另一份学期不同的课表时，停在
    //    「按旧表算出的周次」，看到的是新表的第 N 周而不是当前周。
    //    `_loadSemesterStart` / `_changeSemesterStart` 都重算并跳页，这里漏了。
    final startChanged = _semesterStart != snap.semesterStart;
    final newWeek = CourseStorage.teachingWeek(
        widget.initialDate ?? DateTime.now(),
        snap.semesterStart ??
            CourseStorage.defaultSemesterStart(DateTime.now()));

    setState(() {
      _courses = snap.courses;
      _tables = snap.tables;
      _activeTableId = snap.active.id;
      _tableName = snap.active.name;
      _semesterStart = snap.semesterStart;
      if (startChanged) _selectedWeek = newWeek;
    });
    if (startChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_pageController.hasClients) return;
        _pageController.jumpToPage((_selectedWeek - 1)
            .clamp(0, CourseStorage.weekPageCount(_todayWeekday) - 1));
      });
    }
    // 进入课表自动把今日课程同步为待办（去重，不打扰）。
    await _syncTodayCoursesToTodos();
    // 先自愈脏数据（未来日期却被标完成的课程待办），再自动划掉已结束课程。
    // 顺序不能颠倒：否则未来日期的课会显示成已完成。
    await CourseTodoService.migrateCourseTodoHistory();
    await CourseTodoService.repairFutureCompletedCourses();
    // v2.4.0：课程已结束的自动划掉（与首页共用同一判定，避免两处口径不一致）。
    await CourseTodoService.autoCompleteFinishedCourses();
    _queuePrompts();
  }

  /// 「第 1 周从哪天开始」的首次提醒本页面生命周期内只弹一次。
  bool _semesterAsked = false;

  /// 背景色引导是否正在显示 —— 避免「第 1 周」对话框和它同时弹出来。
  bool _welcomeOpen = false;

  /// 背景色引导的展示流程是否正在进行 —— 防止「加载完成」与「切入课表页」
  /// 两个入口同时通过 `course_welcome_shown` 检查、叠出两层引导。
  bool _welcomeBusy = false;

  /// 五星评价开关（服务端 `egg_enabled`；拉取失败按开启处理）。
  bool _ratingEnabled = true;

  /// 配置请求是否已经落地。未落地前不要弹评价，否则默认值 true 会抢跑。
  bool _ratingConfigReady = false;
  late final Future<void> _ratingConfigFuture;

  /// 「第 1 周从哪天开始」对话框正在显示。
  bool _semesterOpen = false;

  /// 课程冲突对话框正在显示。
  bool _conflictOpen = false;

  /// 评价弹窗进行中，防止并发叠出多个弹窗。
  bool _ratingBusy = false;

  /// 本进程内已确认弹过（或已读盘确认弹过），省掉每次进入的存储读取。
  bool _ratingDone = false;

  /// 进入次数累加互斥：避免同一次进入被两个入口各加一次。
  bool _entryCounting = false;

  /// 本次停留在课表页是否已计数；离开课表页后重置，下次进入再算一次。
  bool _countedThisVisit = false;

  /// 首次自动导入后，提醒用户确认「第 1 周从哪天开始」——**只提醒一次**。
  Future<void> _maybeAskSemesterStart() async {
    if (_semesterAsked || _courses.isEmpty) return;
    // 引导层开着时不插队，等它关掉再弹（不标记已弹，下次还会来）
    if (_welcomeOpen) return;
    if (await CourseStorage.loadSemesterStartConfirmed()) return;
    if (!_canPrompt || _semesterAsked) return;
    _semesterAsked = true; // 无论用户选不选都只弹一次
    await _askSemesterStart();
  }

  /// 弹「选择第 1 周」的居中对话框（v1.0.9 重做）。
  ///
  /// 以前直接开一个 31 格日历，用户要自己算「第 1 周的周一是哪天」——
  /// 这正是用户说的「首周选择」体感差的地方。现在是**结果导向**：
  /// 主体直接显示「今天将是第 N 周 · 周X」，并给两个一键选项（本周一 / 上周一），
  /// 只有这两个都不对时才展开日历手动挑。挑完立刻把「第 N 周」回显在同一行，
  /// 用户不需要在脑子里算日期与周次的换算。
  Future<void> _askSemesterStart() async {
    final suggested = CourseStorage.mondayOf(_effectiveStart);
    DateTime? picked;
    _semesterOpen = true;
    try {
      picked = await showDialog<DateTime>(
        context: context,
        builder: (ctx) => _SemesterStartDialog(
          suggested: suggested,
          firstDate: DateTime(suggested.year - 1, 1, 1),
          lastDate: DateTime(suggested.year + 1, 12, 31),
        ),
      );
    } finally {
      _semesterOpen = false;
    }
    // 🔴 2026-11-04 审查 P2：原来不管用户选没选，这里都会
    //    `markSemesterStartConfirmed()`。而点「用默认值」/ 点 × 返回的都是
    //    null —— 于是「直接关掉对话框」也被永久记成「用户已确认」，
    //    开学日仍是自动估算值（9/7 或 2/24 所在周一）。若真实开学日差
    //    1~2 周，教学周会一直算错，而且**再也不会主动纠正**（唯一入口
    //    藏在「第 N 周 ▾」下拉里）。
    //
    //    现在的口径：**只有真选了日期才算确认**。点「用默认值」保留估算
    //    但仍允许下次再问（对话框本身有「本周一开始」这类一眼选项，
    //    再问一次的骚扰成本远低于周次长期算错）。
    if (picked == null || !mounted) return;
    await CourseStorage.markSemesterStartConfirmed();
    await _changeSemesterStart(picked);
  }

  /// 本页是否是用户**当前正在看**的页（预热阶段不算）。
  bool get _isUserFacingPage => CurrentTab.current == NavPageRef.course;

  /// 注销「用户进入」监听（页面销毁时必须调用，否则回调打到已销毁的 State）。
  void Function()? _unsubEntered;

  /// 用户真正切到课表页 → 计入一次「进入」并补弹一次性引导/评价。
  void _onEntered(NavPageRef page) {
    if (!mounted) return;
    if (page != NavPageRef.course) {
      // 离开课表页：下一次切回算新的进入。
      if (_countedThisVisit) _visit++;
      _countedThisVisit = false;
      return;
    }
    if (_countedThisVisit) return;
    _countedThisVisit = true;
    unawaited(
        StorageService.loadGuideSeen('course_long_press_closed').then((seen) {
      if (mounted && seen != _hintDismissed) {
        setState(() => _hintDismissed = seen);
      }
    }));
    unawaited(_onEnterCoursePage());
    // 应用设置也可直接改外观，切回已缓存的课表时重建网格。
    setState(() {});
  }

  Future<void> _maybeShowWelcome() async {
    if (_welcomeBusy || _welcomeOpen) return;
    _welcomeBusy = true;
    try {
      final sp = await SharedPreferences.getInstance();
      if (sp.getBool('course_welcome_shown') == true) return;
      if (!mounted) return;
      // 预热阶段不弹：App 启动会预热所有 Tab（消除切页闪烁），
      // 引导若在 initState 触发就会在用户还没进课表页时误弹。
      // 真正切到课表页时会再调一次 [_maybeShowWelcome]。
      if (!_canPrompt) return;
      _welcomeOpen = true;
      try {
        final picked = await CourseSchemePicker.show(
          context,
          initial: CourseColorScheme.soft,
        );
        if (picked != null) {
          final display = await CourseStorage.loadDisplaySettings();
          final next = CourseStorage.applyAppearance(
              display, CourseStorage.builtInAppearance(picked));
          await CourseStorage.saveDisplaySettings(next);
          final id = await CourseStorage.activeTableId();
          final effective = await CourseStorage.loadDisplayForTable(id);
          CourseStorage.applyDisplayToCache(effective);
          if (mounted) setState(() {});
          unawaited(WidgetSyncService.syncTodayCourses());
        }
        await sp.setBool('course_welcome_shown', true);
      } catch (_) {
        _toast(S.tr('操作失败，请重试'));
      } finally {
        _welcomeOpen = false;
      }
    } finally {
      _welcomeBusy = false;
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// 将今日课程同步为待办（去重）。
  /// 统一走 CourseTodoService，避免课表页与首页两套生成逻辑不一致。
  Future<void> _syncTodayCoursesToTodos({bool manual = false}) async {
    final added = await CourseTodoService.syncCoursesForDate(DateTime.now());
    if (manual) {
      _toast(added > 0
          ? S.trArgs('已同步 {n} 门课程到待办', {'n': added})
          : S.tr('今日课程已在待办中'));
    }
  }

  /// 调整上课时间：编辑每节课的开始/结束时刻，作用于整个课表并持久化。
  Future<void> _showTimeEditDialog() async {
    final startCtls = <TextEditingController>[];
    final endCtls = <TextEditingController>[];
    for (final b in _blocks) {
      final parts = b.time.split('\n');
      startCtls
          .add(TextEditingController(text: parts.isNotEmpty ? parts[0] : ''));
      endCtls
          .add(TextEditingController(text: parts.length > 1 ? parts[1] : ''));
    }
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.tr('调整上课时间')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(S.tr('修改每节课的开始 / 结束时间（如 08:00 / 09:40），将作用于整个课表。'),
                  style: const TextStyle(
                      fontSize: AppTheme.fontSmall, color: Colors.grey)),
              const SizedBox(height: 12),
              for (int i = 0; i < _blocks.length; i++) ...[
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: startCtls[i],
                        decoration: InputDecoration(
                          labelText: S.trArgs(
                              '第{label}节 开始', {'label': _blocks[i].label}),
                          hintText: '08:00',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: endCtls[i],
                        decoration: InputDecoration(
                          labelText: S.tr('结束'),
                          hintText: '09:40',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(S.tr('取消')),
          ),
          TextButton(
            onPressed: () async {
              // 🔴 2026-11-04 审查 P2：这里原来是「输入什么存什么」。
              //    TextField 只有 hintText，没有 keyboardType / 校验，
              //    于是「8点」「08：00」（全角冒号）甚至空串都能保存。
              //    而 `CourseStorage.loadSlotEndMap` 用 `!last.contains(':')`
              //    过滤 —— 全角冒号、空串、`8点` 全被跳过，该节回落到默认
              //    时刻，与用户看到的表盘不一致，「下课即自动完成」按错误
              //    时刻触发或永不触发。
              final bad = <String>[];
              final updated = <CourseBlock>[];
              for (int i = 0; i < _blocks.length; i++) {
                final s = startCtls[i].text.trim();
                final e = endCtls[i].text.trim();
                if (!_kClockRe.hasMatch(s) || !_kClockRe.hasMatch(e)) {
                  bad.add(S.trArgs('第{label}节', {'label': _blocks[i].label}));
                  continue;
                }
                updated.add(CourseBlock(
                  label: _blocks[i].label,
                  period: _blocks[i].period,
                  start: _blocks[i].start,
                  end: _blocks[i].end,
                  time: '$s\n$e',
                ));
              }
              if (bad.isNotEmpty) {
                _toast(S.trArgs(
                    '{parts}的时间格式不对，请按 08:00 填写', {'parts': bad.join('、')}));
                return;
              }
              Navigator.of(ctx).pop();
              if (!mounted) return;
              setState(() => _blocks = updated);
              await CourseStorage.saveTimeBlocks(
                updated.map((b) => b.toJson()).toList(),
              );
              _toast(S.tr('上课时间已更新'));
            },
            child: Text(S.tr('保存')),
          ),
        ],
      ),
    );
    // 🔴 释放弹窗里的输入框控制器（每次打开泄漏 22 个）：
    //    TextEditingController 持有 ValueNotifier 与内部监听列表。
    for (final c in [...startCtls, ...endCtls]) {
      c.dispose();
    }
  }

  Future<void> _saveCourse(Course course) async {
    // v1.6.1：手动添加/编辑课程也查时间冲突（此前只有同步与冲突格才检测）——
    // 与表内其它课「同星期 + 节次相交 + 有共同周」即提示，用户可坚持保存。
    final conflicts = CourseStorage.detectConflicts(
      _courses.where((c) => c.id != course.id).toList(),
      <Course>[course],
    );
    if (conflicts.isNotEmpty && mounted) {
      final other = conflicts.first.local; // local = 表内已有的那门
      final more = conflicts.length > 1
          ? S.trArgs('（等 {n} 处）', {'n': conflicts.length})
          : '';
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLg)),
          title: Text(S.tr('时间冲突'),
              style: TextStyle(
                  fontSize: AppTheme.fontTitle, fontWeight: FontWeight.bold)),
          content: Text(
            S.trArgs('「{a}」与「{b}」（{slot}）时间重叠{more}。\n仍然保存吗？', {
              'a': course.name,
              'b': other.name,
              'slot': _slotLabel(other),
              'more': more,
            }),
            style: const TextStyle(fontSize: AppTheme.fontBody, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(S.tr('返回修改'), style: TextStyle(color: Colors.grey)),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(S.tr('仍然保存')),
            ),
          ],
        ),
      );
      if (go != true || !mounted) return;
    }
    final list = await ref.read(courseProvider.notifier).upsert(course);
    if (!mounted) return;
    setState(() => _courses = list);
    CourseReminderService.rescheduleAll(); // v2.2.21 课表变更→重排上课提醒
  }

  /// 「周X 第a-b节」时段文案（冲突弹窗共用）。
  String _slotLabel(Course c) {
    final wd = switch (c.weekday) {
      0 => S.tr('每天'),
      -1 => S.tr('工作日'),
      _ => S.trArgs('周{n}', {'n': c.weekday}),
    };
    return S
        .trArgs('{wd} 第{s}-{e}节', {'wd': wd, 's': c.startSlot, 'e': c.endSlot});
  }

  Future<void> _deleteCourse(Course course) async {
    final list = await ref.read(courseProvider.notifier).remove(course.id);
    if (!mounted) return;
    setState(() => _courses = list);
    CourseReminderService.rescheduleAll(); // v2.2.21 课表变更→重排上课提醒
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(S.trArgs('已删除「{name}」', {'name': course.name})),
        action: SnackBarAction(
          label: S.tr('撤销'),
          onPressed: () async {
            // 同一个 Course、同一个 id 放回去，提醒与小组件都会按原样恢复。
            final restored =
                await ref.read(courseProvider.notifier).upsert(course);
            if (!mounted) return;
            setState(() => _courses = restored);
            CourseReminderService.rescheduleAll();
          },
        ),
      ));
  }

  /// 当前学期开始日 ISO 字符串（供单双周判断使用）。
  /// 公共实现见 CourseStorage.semesterStartIso（审查报告前端第 6 项）。
  ///
  /// 注：原「导入后提示学期开始周」(_promptSemesterStartAfterImport) 已删除 ——
  /// 同步改成自动/静默之后它没有调用点了；调整开学日的入口在顶部
  /// 「第 N 周」下拉里（CourseDayHeader → showCourseDatePicker），并未丢失。

  // ============ 多课表：顶部 chip + 向下展开的切换面板 ============

  /// 顶部第二行的「课表名 ▾」，点它向下展开切换面板。
  ///
  /// 样式刻意与旁边「今日 N 门」**区分开**：那个是填充底（状态徽标，不可点），
  /// 这个是描边（可点入口）。两个长得一样的话，用户不知道哪个能点。
  Widget _buildTableChip(Color fg) {
    final t = context.tokens;
    if (t.isNativeChrome) {
      return LiquidChromeMetalButton(
        onTap: () => setState(() => _tablePanelOpen = !_tablePanelOpen),
        tone: LiquidChromeMetalTone.silver,
        borderRadius: 999,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        elevated: false,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                _tableName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  fontWeight: FontWeight.w600,
                  color: t.ink,
                ),
              ),
            ),
            const SizedBox(width: 1),
            AnimatedRotation(
              turns: _tablePanelOpen ? 0.5 : 0,
              duration: const Duration(milliseconds: 160),
              child: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: t.ink,
              ),
            ),
          ],
        ),
      );
    }

    return InkWell(
      onTap: () => setState(() => _tablePanelOpen = !_tablePanelOpen),
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        padding: EdgeInsets.symmetric(
            horizontal: t.isAiry ? 9 : 7, vertical: t.isAiry ? 6 : 3),
        decoration: BoxDecoration(
          color: t.isAiry ? t.accentWash : null,
          border:
              t.isAiry ? null : Border.all(color: fg.withValues(alpha: 0.28)),
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (t.isAiry && MediaQuery.sizeOf(context).width >= 360) ...[
              Icon(Icons.layers_outlined, size: 15, color: fg),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                _tableName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    fontWeight: FontWeight.w600,
                    color: fg),
              ),
            ),
            const SizedBox(width: 1),
            AnimatedRotation(
              turns: _tablePanelOpen ? 0.5 : 0,
              duration: const Duration(milliseconds: 160),
              child:
                  Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: fg),
            ),
          ],
        ),
      ),
    );
  }

  /// 头部下方**向下展开**的「切换课表」面板。
  ///
  /// 用内联展开而不是居中弹窗：切换是高频且轻的动作，
  /// 「点一下表名看看还有哪几份」就该在原地解决，不该盖住整张课表。
  /// 只有「导入一份新课表」才弹居中盒子 —— 那个要填表单，需要专注。
  /// 顶部卡片/面板底色：**跟随自定义背景**。
  /// 有图 → 半透明白（露出图片）；纯色 → 背景色提亮一档（同调但能区分开）。
  Color _topPanelColor(Color surfaceColor) {
    if (CourseStorage.backgroundImageCache.isNotEmpty) {
      return surfaceColor.withValues(alpha: 0.86);
    }
    final c = CourseStorage.backgroundColorCache;
    if (c == null) return surfaceColor;
    // 🔴 2026-11-04（第二次修正）：上一版把 `backgroundDimCache`（默认 0.72）
    //    当成**叠黑**用了 —— 纯色背景路径先 `alphaBlend(黑 0.72, 背景色)` 再叠
    //    12% 表面色，结果顶部卡片变成一块近乎全黑的方框，用户反馈
    //    「课程表顶部盒子出现黑色层覆盖」（2026-11-04 m18409 #2）。
    //    `backgroundDim` 的语义是「背景**图**的蒙层浓度」，纯色背景根本没有图，
    //    不该参与。正确做法：卡片仍然用表面色（浅色白 / 深色 1E1E1E），
    //    只让背景色**透上来一点点**（16%），这样既看得出跟随了背景，
    //    也不会把卡片压黑。
    return Color.alphaBlend(
        CourseBackground.displayColor(context, Color(c)).withValues(alpha: .16),
        surfaceColor);
  }

  Widget _buildTablePanel(Color surfaceColor) {
    final sub = context.textSecondary;
    final t = context.tokens;
    final stompOff = t.useHardShadow ? t.hardShadowOffset : 0.0;
    Widget panelContent() => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < _tables.length; i++) ...[
              _buildTableRow(_tables[i], sub),
              if (i != _tables.length - 1)
                Divider(height: 1, thickness: 0.5, color: context.borderColor),
            ],
            Divider(height: 10, thickness: 0.5, color: context.borderColor),
            InkWell(
              onTap: _showNewTableImportDialog,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                child: Row(
                  children: [
                    Icon(Icons.add_rounded,
                        size: 17, color: context.actionColor),
                    const SizedBox(width: 8),
                    Text(S.tr('导入一份新课表'),
                        style: TextStyle(
                            fontSize: AppTheme.fontBody,
                            fontWeight: FontWeight.w500,
                            color: context.actionColor)),
                  ],
                ),
              ),
            ),
          ],
        );
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      alignment: Alignment.topCenter,
      child: !_tablePanelOpen
          ? const SizedBox(width: double.infinity)
          : t.isNativeGlass
              ? LiquidGlassSurface(
                  borderRadius: t.radiusMd,
                  margin: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: panelContent(),
                )
              : t.isNativeChrome
                  ? LiquidChromeSurface(
                      borderRadius: t.radiusMd,
                      margin: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: panelContent(),
                    )
                  : Container(
                      margin: EdgeInsets.fromLTRB(
                          10, 0, 10 + stompOff, 6 + stompOff),
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      decoration: t.style.isClassic
                          ? BoxDecoration(
                              border: Border.all(color: context.borderColor),
                              color: _topPanelColor(surfaceColor),
                              borderRadius:
                                  BorderRadius.circular(AppTheme.radiusMd),
                            )
                          : t.cardDecoration(radius: AppTheme.radiusMd),
                      child: panelContent(),
                    ),
    );
  }

  /// 展开面板里的一份课表：勾选态 + 名字 + 门数。
  Widget _buildTableRow(CourseTable t, Color sub) {
    final isActive = t.id == _activeTableId;
    return InkWell(
      onTap: () => _switchTable(t.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              child: isActive
                  ? Icon(Icons.check_rounded,
                      size: 17, color: context.actionColor)
                  : null,
            ),
            Expanded(
              child: Text(
                t.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTheme.fontBody,
                  fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
                  color: isActive ? context.actionColor : context.textPrimary,
                ),
              ),
            ),
            Text(S.trArgs('{n} 门', {'n': t.courses.length}),
                style: TextStyle(fontSize: AppTheme.fontSmall, color: sub)),
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              icon: Icon(Icons.edit_outlined, size: 16, color: sub),
              tooltip: S.tr('重命名'),
              onPressed: () => _renameTableRow(t),
            ),
            // 只有一份时不显示删除（存储层也不允许删最后一份）
            if (_tables.length > 1)
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.delete_outline_rounded, size: 18, color: sub),
                tooltip: S.tr('删除这份课表'),
                onPressed: () => _deleteTable(t),
              ),
          ],
        ),
      ),
    );
  }

  /// 切到另一份课表。切完本页 + 首页立刻重载，并通知小组件与上课提醒。
  ///
  /// 有 courseProvider 这个唯一数据源：课表页与首页都 `ref.listen` 它，
  /// 所以只要 `load()` 一次，两处自动跟进 —— 不需要额外的广播信号。
  Future<void> _switchTable(String id) async {
    if (id != _activeTableId) {
      final ok = await CourseStorage.switchTable(id);
      if (!ok) return;
      // 桌面小组件 / 上课提醒：它们不认 courseProvider，得主动通知
      unawaited(WidgetSyncService.syncTodayCourses());
      unawaited(CourseReminderService.rescheduleAll());
      await ref.read(courseProvider.notifier).load();
    }
    if (!mounted) return;
    setState(() => _tablePanelOpen = false);
    await _load();
    if (!mounted) return;
    _toast(S.trArgs('已切换到「{name}」', {'name': _tableName}));
  }

  /// 重命名当前课表（顶部表名旁的小铅笔）。
  Future<void> _renameTableRow(CourseTable t) async {
    final ctl = TextEditingController(text: t.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.tr('重命名课表'),
            style: const TextStyle(fontSize: AppTheme.fontTitle)),
        content: TextField(
          controller: ctl,
          autofocus: true,
          maxLength: 16,
          decoration: InputDecoration(
            hintText: S.tr('例如 我的课表'),
            counterText: '',
            isDense: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(S.tr('取消'), style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () {
              final v = ctl.text.trim();
              if (v.isEmpty) return;
              Navigator.of(ctx).pop(v);
            },
            child: Text(S.tr('确定'),
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
    // 🔴 释放输入框控制器（否则每次重命名泄漏一个）。
    ctl.dispose();
    if (name == null || !mounted) return;
    final ok = await CourseStorage.renameTable(t.id, name);
    if (!ok || !mounted) return;
    await _load();
    if (!mounted) return;
    _toast(S.trArgs('已重命名为「{name}」', {'name': name}));
  }

  /// 删除一份课表（展开面板每行的垃圾桶图标）。
  ///
  /// 存储层有两条硬规则：**最后一份不许删**；删掉当前激活那份时自动切到剩下的第一份。
  Future<void> _deleteTable(CourseTable t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.tr('删除课表'),
            style: const TextStyle(fontSize: AppTheme.fontTitle)),
        content: Text(S.trArgs('「{name}」的课表将被删除，无法恢复。', {'name': t.name}),
            style: const TextStyle(fontSize: AppTheme.fontBody)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(S.tr('取消'), style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(S.tr('删除'),
                style: const TextStyle(
                    fontWeight: FontWeight.w600, color: Color(0xFFE24B4A))),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final wasActive = t.id == _activeTableId;
    final deleted = await CourseStorage.deleteTable(t.id);
    if (!mounted) return;
    if (!deleted) {
      _toast(S.tr('至少要保留一份课表'));
      return;
    }
    if (wasActive) {
      // 激活的那份被删了 → 存储层已自动切到第一份，小组件/上课提醒跟着换
      unawaited(WidgetSyncService.syncTodayCourses());
      unawaited(CourseReminderService.rescheduleAll());
      await ref.read(courseProvider.notifier).load();
    }
    await _load();
    if (!mounted) return;
    _toast(wasActive
        ? S.trArgs('已删除，已切换到「{name}」', {'name': _tableName})
        : S.trArgs('已删除「{name}」', {'name': t.name}));
  }

  // ---------------- 「导入一份新课表」 ----------------

  static const int _kMethodAccount = 0;
  static const int _kMethodClass = 1;
  static const int _kMethodPdf = 2;

  /// 三种导入方式的显示名与图标（收起的那行 + 展开的卡片共用）。
  ///
  /// 2026-11-04（用户 m20128 #3）：补上 PDF 这一路 —— 教务系统「课表 → 导出/打印」
  /// 下载的 PDF 现在能直接解析成课程（`CoursePdfParser`，本地跑，不上传）。
  static const Map<int, (String, IconData)> _kMethods = {
    _kMethodAccount: ('输入账密快速导入', Icons.key_rounded),
    _kMethodClass: ('跨专业自选（按班级）', Icons.school_rounded),
    _kMethodPdf: ('从 PDF 课表导入', Icons.picture_as_pdf_rounded),
  };

  /// 「导入一份新课表」的居中对话框。
  ///
  /// 🔴 这里说的「新课表」基本就是**别人的课表** —— 把同学/朋友的课表也存进来，
  ///    之后在顶部那个列表里随时切着看。
  ///
  /// 版式：可选项统一实底 + 细边框、不放说明性小字、
  /// 第 1 周默认学期估算值（秋季 9.7）、导入方式平铺直选。
  Future<void> _showNewTableImportDialog() async {
    final nowYear = DateTime.now().year;
    final yearList = [nowYear - 1, nowYear, nowYear + 1];
    var xnm = '$nowYear';
    var xqm = '3';
    var start = CourseStorage.autoSemesterStart('$nowYear', '3');
    var method = _kMethodAccount;
    // 导入方式默认收起（只显示当前那一行），点一下再展开三选一。
    var methodOpen = false;
    final nameCtl = TextEditingController(
        text: S.trArgs('课表 {n}', {'n': _tables.length + 1}));
    final fg = context.textPrimary;
    final sub = context.textSecondary;

    final ok = await showDialog<bool>(
      context: context,
      // 表单里有用户刚输入的课表名，点外面不该把它丢掉。
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          // 弹窗本体也走 App 的标准卡片风格：白底 + 1px 细边框 + 20 圆角 + 无阴影。
          // 以前是默认 AlertDialog（自带阴影和系统圆角），和全 App 的卡片风格不搭。
          backgroundColor: context.cardColor,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            side: BorderSide(color: context.borderColor),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
          contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
          actionsPadding: const EdgeInsets.fromLTRB(12, 0, 16, 10),
          title: Text(S.tr('导入一份新课表'),
              style: const TextStyle(
                  fontSize: AppTheme.fontHeading, fontWeight: FontWeight.w600)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 课表名称：一行够用（2026-11-04 用户 m20128 #3「压缩课表名称输入框」）。
                Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: context.subtleFill,
                    border: Border.all(color: context.borderColor),
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  ),
                  child: Center(
                    child: TextField(
                      controller: nameCtl,
                      style: TextStyle(fontSize: AppTheme.fontBody, color: fg),
                      decoration: InputDecoration(
                        hintText: S.tr('课表名字，例如：张同学的课表'),
                        hintStyle:
                            const TextStyle(fontSize: AppTheme.fontSmall),
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                // 2026-11-04（用户 m20455 #4）：学年 / 学期两个下拉框改成
                // **一个滚轮选择器**（与成绩页、待办同一套交互）。
                // 下拉框的问题：两年一共 4 个学期，展开再选要点两次，
                // 而且 `第 1 学期 / 第 2 学期` 两个下拉框互相独立，
                // 用户很难一眼看出「我现在选的是哪一年哪一学期」。
                InkWell(
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  onTap: () async {
                    final picked = await showSemesterPicker(
                      context,
                      labels: _semesterOptions(yearList),
                      currentIndex: _semesterOptionIndex(yearList, xnm, xqm),
                      title: S.tr('选择学年学期'),
                    );
                    if (picked == null) return;
                    final opt = _parseSemesterOption(
                        _semesterOptions(yearList)[picked]);
                    setDlg(() {
                      xnm = opt.$1;
                      xqm = opt.$2;
                      start = CourseStorage.autoSemesterStart(xnm, xqm);
                    });
                  },
                  child: _dialogBox(
                    child: Row(children: [
                      Icon(Icons.event_note_rounded,
                          size: 16, color: context.actionColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_semesterLabel(xnm, xqm),
                            style: TextStyle(
                                fontSize: AppTheme.fontBody, color: fg)),
                      ),
                      Icon(Icons.expand_more_rounded, size: 18, color: sub),
                    ]),
                  ),
                ),
                const SizedBox(height: 8),
                // 2026-11-04（用户 m20128 #3）：**去掉「第 1 周定位」**。
                // 导入的是别人/别的专业的课表，用户本来也不知道对方从哪周开始；
                // 而学期第 1 周在导入完成后仍可在课表页顶部随时改，不必在这里卡一道。
                // `start` 仍按所选学年学期自动估算，只用于落库，不再让用户选。
                // 2026-11-04（用户 m20455 #4）：这一块加一行小标题「导入方式」，
                // 否则收起状态下只是一行「输入账密快速导入」，用户不知道它是可以展开的。
                Padding(
                  padding: const EdgeInsets.only(left: 2, bottom: 6),
                  child: Text(S.tr('导入方式'),
                      style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          fontWeight: FontWeight.w600,
                          color: sub)),
                ),
                // 导入方式：收起时只显示当前那一行，点开再三角择一（#3「三种导入方式叠起来（可展开）」）。
                InkWell(
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  onTap: () => setDlg(() => methodOpen = !methodOpen),
                  child: _dialogBox(
                    child: Row(children: [
                      Icon(_kMethods[method]!.$2,
                          size: 16, color: context.actionColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(S.tr(_kMethods[method]!.$1),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: AppTheme.fontBody, color: fg)),
                      ),
                      Icon(
                          methodOpen
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 18,
                          color: sub),
                    ]),
                  ),
                ),
                if (methodOpen) ...[
                  const SizedBox(height: 6),
                  for (final entry in _kMethods.entries)
                    if (entry.key != method) ...[
                      _methodCard(
                        title: S.tr(entry.value.$1),
                        icon: entry.value.$2,
                        selected: false,
                        onTap: () => setDlg(() {
                          method = entry.key;
                          methodOpen = false;
                        }),
                      ),
                      const SizedBox(height: 6),
                    ],
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(S.tr('取消'), style: TextStyle(color: Colors.grey)),
            ),
            // 主动作用「黑底白字」实心按钮：整个弹窗唯一的主按钮，
            // 黑白极简风里比灰色文字按钮更有分量。
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                elevation: 0,
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm)),
              ),
              child: Text(S.tr('开始导入'),
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );

    // 🔴 释放输入框控制器（否则每次新建课表泄漏一个）。
    var name = nameCtl.text.trim().isEmpty
        ? S.trArgs('课表 {n}', {'n': _tables.length + 1})
        : nameCtl.text.trim();
    nameCtl.dispose();
    if (ok != true || !mounted) return;
    setState(() {
      _tablePanelOpen = false;
      // v1.6.8：抓教务要几秒到十几秒，此前**没有任何反馈**（用户反馈
      // 「导入他人课表交互不明显」）—— 现在拉起加载遮罩，直到出结果。
      _importing = true;
    });

    final beforeTableId = _activeTableId;
    List<Course>? imported;
    // 🔴 v1.6.3：整段导入流程此前**没有异常兜底** —— 教务侧任何失败（验证码识别、
    // 账密错误、网络异常）都会静默中断，用户看到的就是「点了导入没反应」。
    // 现在统一捕获并把原因提示出来。
    try {
      if (method == _kMethodPdf) {
        // PDF 路线：本地解析，不上传任何文件。
        final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['pdf'],
          withData: true,
        );
        final bytes = picked?.files.firstOrNull?.bytes;
        if (bytes == null || bytes.isEmpty) {
          if (mounted) setState(() => _importing = false);
          return;
        }
        final parsed = CoursePdfParser.parse(bytes);
        if (parsed.courses.isEmpty) {
          if (mounted) {
            setState(() => _importing = false);
            _toast(S.tr('这份 PDF 里没解析出课程，可能不是教务系统导出的课表'));
          }
          return;
        }
        imported = parsed.courses;
        final t = (parsed.title ?? '').trim();
        if (t.isNotEmpty) name = t;
      } else if (method == _kMethodAccount) {
        // 账密：问「导入谁的课表」，拿对方的账密去取
        final cred = await _askOtherAccount();
        if (cred == null || !mounted) {
          // 🔴 用户点「取消」必须复位 _importing：否则全屏遮罩永久挂着，
          //    课表页变成不可交互的死页，只能杀进程。
          if (mounted) setState(() => _importing = false);
          return;
        }
        final resp = await ApiService.fetchSchedule(
          username: cred.$1,
          password: cred.$2,
          xnm: xnm,
          xqm: xqm,
        );
        final data = resp['data'] as Map<String, dynamic>? ?? {};
        final raw = (data['courses'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        imported = raw.map(_courseFromJson).whereType<Course>().toList();
      } else {
        // 跨专业自选：进班级选择页挑班 → 预览确认
        final result = await Navigator.of(context).push(
          MaterialPageRoute<Map<String, dynamic>>(
            builder: (_) => ClassPickerPage(xnm: xnm, xqm: xqm),
          ),
        );
        if (result == null || !mounted) {
          // 🔴 同上：取消选班也要复位 _importing。
          if (mounted) setState(() => _importing = false);
          return;
        }
        imported =
            (result['courses'] as List? ?? []).whereType<Course>().toList();
      }
    } catch (e) {
      if (mounted) {
        debugPrint('[CourseTableHome] 导入课表方案失败: $e');
        _toast(S.tr('导入失败，请确认文件来自掌上锡院'));
      }
      return;
    } finally {
      // 🔴 兜底复位：无论正常、异常还是提前 return，都必须把 _importing 落下，
      //    否则加载遮罩会永久挡住整个页面（用户点「取消」也会中招）。
      if (mounted && _importing) {
        setState(() => _importing = false);
      }
    }

    if (!mounted) return;
    if (imported.isEmpty) {
      setState(() => _importing = false);
      _toast(S.tr('该班级本学期没有已发布的课表数据'));
      return;
    }
    await CourseStorage.createTable(
      name: name,
      courses: imported,
      semesterStart: start,
      // 第 1 周是用户亲手选的 → 记成 user，别再弹「请确认第 1 周」
      semesterStartSource: CourseTable.srcUser,
      // 2026-10-13：班级课表是**别人的/其他专业的** —— 标记 imported，
      // 今后「我的教务」同步绝不会写它（防跨表覆盖）。
      kind: CourseTable.kindImported,
    );
    await ref.read(courseProvider.notifier).load();
    await _load();
    if (!mounted) return;
    setState(() => _importing = false);
    if (_activeTableId != beforeTableId) {
      // 桌面小组件与上课提醒不认 provider，切表后要主动通知
      unawaited(WidgetSyncService.syncTodayCourses());
      unawaited(CourseReminderService.rescheduleAll());
      _toast(S.trArgs('已导入到「{name}」', {'name': _tableName}));
    }
  }

  /// 导入课表时的加载遮罩（v1.6.8）。
  ///
  /// 抓教务要几秒到十几秒，此前点完「开始导入」**没有任何反馈**（用户反馈
  /// 「导入他人课表交互不明显」）—— 现在盖一层遮罩：转圈 + 说明，直到出结果。
  Widget _buildImportingOverlay(BuildContext context) {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.35),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 22),
            decoration: BoxDecoration(
              color: context.surfaceColor,
              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 26,
                  height: 26,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                const SizedBox(height: 14),
                Text(S.tr('正在登录教务并抓取课表…'),
                    style: TextStyle(
                        fontSize: AppTheme.fontBody,
                        fontWeight: FontWeight.w600,
                        color: context.textPrimary)),
                const SizedBox(height: 4),
                Text(S.tr('首次登录会慢一些，请稍候'),
                    style: TextStyle(
                        fontSize: AppTheme.fontSmall,
                        color: context.textTertiary)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 抓取器一行 JSON → [Course]。
  ///
  /// 🔴 2026-10-16 修复「账密导入他人课表 → 全部落到第一节」：
  ///    这里原本**自己抄了一份**解析，直接读 `start_slot` 并用 1 兜底，
  ///    而个人课表返回的是区间串 `slots: "1-2"`、**没有** `start_slot`
  ///    ⇒ 每门课的节次都变成 1，全挤在第一节。
  ///    现在统一走 [CourseSyncService.courseFromRaw]（与「我的课表同步」同一份解析）。
  Course? _courseFromJson(Map<String, dynamic> m) =>
      CourseSyncService.courseFromRaw(m, prefix: 'imp');

  /// 问「要导入谁的课表」—— 同学/朋友的统一认证学号与密码。
  ///
  /// 返回 null 表示取消（或没填全）。
  /// ⚠️ 密码只用于**这一次**抓取：直接塞进请求体，不在本机任何地方落盘。
  Future<(String, String)?> _askOtherAccount() async {
    final fg = context.textPrimary;
    final userCtl = TextEditingController();
    final pwdCtl = TextEditingController();
    var obscure = true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(S.tr('导入谁的课表'),
              style: const TextStyle(fontSize: AppTheme.fontTitle)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _dialogBox(
                child: TextField(
                  controller: userCtl,
                  keyboardType: TextInputType.number,
                  style: TextStyle(fontSize: AppTheme.fontBody, color: fg),
                  decoration: InputDecoration(
                    hintText: S.tr('对方的学号'),
                    hintStyle: const TextStyle(fontSize: AppTheme.fontBody),
                    isDense: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _dialogBox(
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: pwdCtl,
                      obscureText: obscure,
                      style: TextStyle(fontSize: AppTheme.fontBody, color: fg),
                      decoration: InputDecoration(
                        hintText: S.tr('对方统一认证密码'),
                        hintStyle: const TextStyle(fontSize: AppTheme.fontBody),
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => setDlg(() => obscure = !obscure),
                    child: Icon(
                      obscure
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      size: 18,
                      color: context.textSecondary,
                    ),
                  ),
                ]),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(S.tr('取消'), style: TextStyle(color: Colors.grey)),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(S.tr('导入'),
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );

    if (ok != true) {
      userCtl.dispose();
      pwdCtl.dispose();
      return null;
    }
    final u = userCtl.text.trim();
    final p = pwdCtl.text;
    userCtl.dispose();
    pwdCtl.dispose();
    if (u.isEmpty || p.isEmpty) return null;
    return (u, p);
  }

  /// 导入对话框中的选项与表单使用同一套填充色和边框。
  Widget _dialogBox({required Widget child}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: context.subtleFill,
          border: Border.all(color: context.borderColor),
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        ),
        child: child,
      );

  /// 「导入方式」展开后的一项。
  Widget _methodCard({
    required String title,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          // 选中：**同样的 1px 细边框**，只是换成主题色，再垫一层极淡的底色 ——
          // 不再用加粗边框（1.2px 黑边和周围的细边框放一起会显得突兀）。
          color: selected
              ? context.actionColor.withValues(alpha: 0.04)
              : context.subtleFill,
          border: Border.all(
            color: selected ? context.actionColor : context.borderColor,
            width: 1,
          ),
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        ),
        child: Row(children: [
          Icon(icon, size: 17, color: context.actionColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(title,
                style: TextStyle(
                    fontSize: AppTheme.fontBody, color: context.textPrimary)),
          ),
          if (selected)
            Icon(Icons.check_rounded, size: 17, color: context.actionColor),
        ]),
      ),
    );
  }

  Future<void> _clearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.tr('清空全部课程')),
        content: Text(S.tr('将删除所有自主添加与导入的课程，确定继续？')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(S.tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(S.tr('清空'), style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(courseProvider.notifier).clear();
      // 「已确认过的冲突」一并清掉 —— 以后重新导入同样的课表，该提醒还是要提醒
      // （否则一次"清空"会把冲突提示永久静音）。
      await StorageService.saveAcknowledgedConflicts(const <String>[]);
      if (!mounted) return; // 等待期间页面可能已被卸载
      setState(() => _courses = []);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 🔴 课程列表统一从 provider 镜像过来。
    //
    // 本页原来是「谁改谁自己 setState」（添加/删除/清空都手写一遍），
    // 这在只有本页能动课表时没问题；加入**自动同步**之后就不成立了 ——
    // 登录时、启动时那两趟同步发生在别处，本页 State 还活着的话，
    // 用户切回课表看到的会是上一次的旧列表（“我都登录了怎么还是空的”）。
    // 所以这里挂一个监听，任何来源的课表变化都同步到本页。
    ref.listen(courseProvider, (prev, next) {
      if (!mounted) return;
      if (identical(prev?.courses, next.courses)) return;
      setState(() => _courses = next.courses);
      _queuePrompts();
    });

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgCache = CourseStorage.backgroundColorCache;
    final bgColor = bgCache == null
        ? context.scaffoldColor
        : CourseBackground.displayColor(context, Color(bgCache));

    // 与 UI_GUIDE「弹窗/面板用 context.surfaceColor」保持一致；
    // 原先这里手写 0xFF1E1E1E，改主题深色底色时不会跟着变（2026-11-01 修）。
    final surfaceColor = context.surfaceColor;
    final now = DateTime.now();
    final monday = CourseStorage.mondayOf(_effectiveStart)
        .add(Duration(days: (_selectedWeek - 1) * 7));

    // 🔴 与网格用**同一个周次**（_selectedWeek）：
    //    之前用 currentWeek（当前自然周）→ 用户翻到别的周时，
    //    网格显示第 N 周而「今日 N 门」仍是当前周的门数（静默错值）。
    final int todayCount =
        _courses.where((c) => c.occursOn(_todayWeekday, _selectedWeek)).length;

    final dates = CourseDayHeader(
      weekInHeader: context.tokens.isAiry,
      isCurrentWeek: !context.tokens.isAiry ||
          DateUtils.isSameDay(CourseStorage.mondayOf(now), monday),
      selectedWeek: _selectedWeek,
      todayWeekday: _todayWeekday,
      semesterStart: _effectiveStart,
      onSemesterStartChanged: _changeSemesterStart,
      onWeekChanged: (w) {
        setState(() => _selectedWeek = w);
        // 周选择器与下方 PageView 双向同步
        if (_pageController.hasClients) {
          _pageController.animateToPage(
            (w - 1).clamp(0, CourseStorage.weekPageCount(_todayWeekday) - 1),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
          );
        }
      },
      isDark: isDark,
    );
    return Scaffold(
      backgroundColor: bgColor,
      // v2.3.9 适配：底部也留安全区，避免课程表最后一行被全面屏手势条遮挡
      body: CourseBackground(
        fallbackColor: bgColor,
        child: Stack(
          fit: StackFit.expand,
          children: [
            SafeArea(
              // 背景延伸到底栏下方，最后一节课仍可滚动到安全区内。
              child: Column(
                children: [
                  if (CourseStorage.compactHeaderCache)
                    Column(children: [
                      _simpleHeader(dates),
                      if (_courses.isNotEmpty && !_hintDismissed)
                        Align(
                            alignment: Alignment.centerRight,
                            child: Padding(
                                padding: const EdgeInsets.only(right: 10),
                                child: _courseHint(
                                    courseBackgroundInk(context) ??
                                        context.textPrimary))),
                    ])
                  else
                    _buildHomeHeader(context, isDark, surfaceColor, now, monday,
                        todayCount, dates),
                  // 多课表：头部下方**向下展开**的切换面板（收起时不占高度）
                  _buildTablePanel(surfaceColor),
                  WeekExamBar(exams: _visibleExams(_selectedWeek)),
                  dates,
                  Expanded(
                    child: PageView.builder(
                      controller: _pageController,
                      // 2026-11-04（m19892 #4）：页数跟随用户设定的显示周数，
                      // 不再固定 25 页（多出来的页永远是空的）。
                      itemCount: CourseStorage.weekPageCount(_todayWeekday),
                      onPageChanged: (i) {
                        final w = i + 1;
                        if (w != _selectedWeek && mounted) {
                          setState(() => _selectedWeek = w);
                        }
                      },
                      itemBuilder: (ctx, i) =>
                          _buildWeekGrid(i + 1, isDark, surfaceColor),
                    ),
                  ),
                ],
              ),
            ),
            if (_importing) _buildImportingOverlay(context),
            if (_showImportTip)
              CoachTipOverlay(
                top: MediaQuery.of(context).padding.top + 64,
                arrowRightInset: 58,
                title: S.tr('可以导入更多课程'),
                message: S.tr('教务系统、PDF 课表、实验课都能导进来；'
                    '同学的课表也能从「锡院在线课表」直接导入。'),
                onDismissed: _dismissImportTip,
              ),
          ],
        ),
      ),
    );
  }

  /// 构建某一教学周的课表网格。
  /// 课程卡片作为绝对定位的 overlay，支持连续多节合并成一块。
  Widget _courseHint(Color ink) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(
            child: Tooltip(
          message: '长按课程可调课、停课或添加待办',
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.touch_app_outlined, size: 14, color: ink),
                const SizedBox(width: 3),
                Text('长按课程', style: TextStyle(fontSize: 12, color: ink)),
              ])),
        )),
        SizedBox.square(
            dimension: 36,
            child: IconButton(
                tooltip: '关闭长按提示',
                padding: EdgeInsets.zero,
                onPressed: _dismissCourseHint,
                icon: Icon(Icons.close_rounded, color: ink, size: 16))),
      ]);

  Widget _simpleHeader(CourseDayHeader dates) {
    final date = CourseStorage.firstVisibleDay(
            _effectiveStart, _selectedWeek, dates.todayWeekday)
        .add(Duration(
            days: CourseStorage.columnOf(
                dates.todayWeekday, dates.todayWeekday)));
    final ink = courseBackgroundInk(context) ?? context.textPrimary;
    final week = _selectedWeek > CourseStorage.weekCountCache
        ? S.tr('学期末')
        : S.trArgs('第{n}周', {'n': _selectedWeek});
    final weekday = S.tr(courseDayLabels[date.weekday - 1]);
    Widget action(IconData icon, String label, VoidCallback? tap, {Key? key}) =>
        IconButton(
            key: key,
            tooltip: S.tr(label),
            onPressed: tap,
            icon: Icon(icon, size: 23),
            color: ink,
            constraints: const BoxConstraints.tightFor(width: 42, height: 48),
            padding: EdgeInsets.zero);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 5, 4),
      child: Row(children: [
        Expanded(
            child: Semantics(
                button: true,
                child: InkWell(
                    onTap: () => dates.pickWeek(context),
                    borderRadius: AppTheme.radiusSmAll,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('$week  $weekday',
                                    style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w600,
                                        height: 1.35,
                                        color: ink)),
                                Text('${date.year}/${date.month}/${date.day}',
                                    style: TextStyle(
                                        fontSize: 14, height: 1.3, color: ink)),
                              ])),
                    )))),
        action(Icons.layers_outlined, '切换课表',
            () => setState(() => _tablePanelOpen = !_tablePanelOpen)),
        action(
            Icons.add_rounded,
            '添加课程',
            () => showCourseFormSheet(context,
                presetWeekday: dates.todayWeekday,
                onSave: _saveCourse,
                onDelete: _deleteCourse)),
        action(Icons.alarm_rounded, '上课提醒', () {
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => const NotificationReminderPage()));
        }, key: _kAlarmBtn),
        action(Icons.file_download_outlined, '导入课表',
            _syncing ? null : _showImportSheet),
        action(Icons.more_horiz_rounded, '课表设置', _openCourseSettings,
            key: _kMoreBtn),
      ]),
    );
  }

  List<WeekExam> _visibleExams(int week) {
    final thisWeek = WeekExam.forWeek(_examRows, _effectiveStart, week);
    if (!CourseStorage.todayLastCache || _todayWeekday == 7) return thisWeek;
    return [
      ...WeekExam.forWeek(_examRows, _effectiveStart, week - 1)
          .where((exam) => exam.day.weekday > _todayWeekday),
      if (week <= CourseStorage.weekCountCache)
        ...thisWeek.where((exam) => exam.day.weekday <= _todayWeekday),
    ];
  }

  Widget _buildWeekGrid(int week, bool isDark, Color surfaceColor) {
    final exams = _visibleExams(week);
    final byId = {for (final exam in exams) exam.id: exam};
    final courses = [
      ..._courses,
      ...exams
          .map((exam) => exam.inGrid(
              _blocks,
              CourseStorage.weekOfColumn(
                  week, exam.day.weekday, _todayWeekday)))
          .whereType<Course>(),
    ];
    final day = CourseStorage.mondayOf(_effectiveStart)
        .add(Duration(days: (week - 1) * 7 + _todayWeekday - 1));
    final current = DateUtils.isSameDay(DateTime.now(), day);
    final grid = CourseWeekGrid(
      isCurrentWeek: !context.tokens.isAiry || current,
      outlineDate: current ? day : null,
      blocks: _blocks,
      todayWeekday: _todayWeekday,
      selectedWeek: week,
      courses: courses,
      examIds: byId.keys.toSet(),
      isDark: isDark,
      surfaceColor: surfaceColor,
      onOpenAdd: (weekday, startSlot, endSlot) => showCourseFormSheet(
        context,
        presetWeekday: weekday,
        presetStartSlot: startSlot,
        presetEndSlot: endSlot,
        onSave: _saveCourse,
        onDelete: _deleteCourse,
      ),
      onCourseActions: (c, w, d) {
        if (byId.containsKey(c.id)) return;
        courseActions(context, c, w, d, () async {
          if (!mounted) return;
          await ref.read(courseProvider.notifier).load();
          if (mounted) await _load();
        }, blocks: _blocks, exams: _examRows, table: _activeTableId);
      },
      onSuspended: (rows, w, d) =>
          restoreSuspended(context, rows, w, d, _activeTableId, () async {
        if (!mounted) return;
        await ref.read(courseProvider.notifier).load();
        if (mounted) await _load();
      }),
      onOpenDetail: (course) => byId.containsKey(course.id)
          ? WeekExam.show(context, [byId[course.id]!])
          : showCourseDetailSheet(
              context,
              course,
              onDelete: (c) => confirmDeleteCourse(
                context,
                c,
                onConfirmed: _deleteCourse,
              ),
              onEdit: (c) => showCourseFormSheet(
                context,
                course: c,
                onSave: _saveCourse,
                onDelete: _deleteCourse,
              ),
            ),
      // v1.6.0：点冲突格 → 冲突解决弹窗（选保留哪门 / 都保留）
      onResolveConflict: (conflicting) => _resolveConflicts([conflicting]),
      onResolveForWeek: (conflicting, week) =>
          _resolveConflicts([conflicting], forWeek: week),
    );
    // v1.6.4：课节高度滑杆 > 0 时按固定行高铺开 —— 装得下就底部留白，
    // 装不下（行高调大）就纵向滚动，不再被压扁。
    final fixedRow = CourseStorage.rowHeightCache;
    if (fixedRow <= 0) return grid;
    final dividerH = CourseStorage.showGridLinesCache
        ? CourseStorage.gridLineWidthCache
        : 0.0;
    final total = _blocks.length * fixedRow + (_blocks.length - 1) * dividerH;
    return SingleChildScrollView(
      child: SizedBox(height: total, child: grid),
    );
  }

  /// 首页风格顶部卡片：日期 + 教学周 + 今日课程数 + 刷新/导入/更多，铺满宽度。
  /// 已按要求缩小高度，给下方课表留出更大空间。
  Widget _buildHomeHeader(
    BuildContext context,
    bool isDark,
    Color surfaceColor,
    DateTime now,
    DateTime monday,
    int todayCount,
    CourseDayHeader dates,
  ) {
    final t = context.tokens;
    // 深色面板上的默认主题色也是深灰，前景需单独校正，不改用户配色。
    final primary = context.actionColor;
    final headerInk =
        isDark ? t.ink : (primary.computeLuminance() > .38 ? t.ink : primary);
    final isStomp = t.style == AppDesignStyle.stompboxGig;
    final stompOff = t.useHardShadow ? t.hardShadowOffset : 0.0;
    final hasBgImg = CourseBackground.image != null;
    final airyInk =
        t.isAiry && !hasBgImg ? courseBackgroundInk(context) ?? t.ink : t.ink;

    Widget actionBtn({
      Key? key,
      required Widget icon,
      required String tooltip,
      required VoidCallback? onPressed,
    }) {
      if (isStomp) {
        final borderColor =
            t.isDark ? const Color(0xFFF4F0E4) : DesignTokens.stompboxInk;
        return Tooltip(
            message: tooltip,
            child: Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 2),
              child: GestureDetector(
                key: key,
                onTap: onPressed,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: t.surface,
                    border: Border.all(color: borderColor, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: borderColor,
                        offset: const Offset(2, 2),
                        blurRadius: 0,
                      ),
                    ],
                  ),
                  child: Center(child: icon),
                ),
              ),
            ));
      }
      if (t.isNativeChrome) {
        return Padding(
          padding: const EdgeInsets.only(left: 6),
          child: LiquidChromeMetalButton(
            key: key,
            onTap: onPressed,
            tooltip: tooltip,
            tone: LiquidChromeMetalTone.silver,
            borderRadius: 999,
            width: 36,
            height: 36,
            padding: EdgeInsets.zero,
            child: icon,
          ),
        );
      }
      return SizedBox.square(
          dimension: t.isAiry ? 44 : 42,
          child: IconButton(
            key: key,
            style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            padding: EdgeInsets.zero,
            icon: icon,
            tooltip: tooltip,
            onPressed: onPressed,
          ));
    }

    final BoxDecoration headerDecoration = t.style.isClassic
        ? BoxDecoration(
            border: Border.all(color: context.borderColor),
            color: _topPanelColor(surfaceColor),
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          )
        : t.cardDecoration(
            color: isStomp
                ? (t.isDark ? t.surface : DesignTokens.stompboxYellow)
                : (hasBgImg ? t.surface.withValues(alpha: 0.88) : t.surface),
            radius: t.radiusMd,
          );

    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        actionBtn(
          key: _kAlarmBtn,
          icon: Icon(
            Icons.alarm_rounded,
            size: isStomp ? 18 : 22,
            color: t.isAiry ? airyInk : (isStomp ? t.ink : headerInk),
          ),
          tooltip: S.tr('上课提醒'),
          onPressed: () {
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const NotificationReminderPage()));
          },
        ),
        actionBtn(
          icon: _syncing
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    valueColor: AlwaysStoppedAnimation(headerInk),
                  ),
                )
              : Icon(
                  Icons.file_download_outlined,
                  size: isStomp ? 18 : 22,
                  color: t.isAiry
                      ? airyInk
                      : t.style.isClassic
                          ? (isDark
                              ? Colors.grey.shade500
                              : const Color(0xFF6B7280))
                          : t.ink,
                ),
          tooltip: S.tr('导入课表'),
          onPressed: _syncing ? null : _showImportSheet,
        ),
        actionBtn(
          key: _kMoreBtn,
          icon: Icon(
            t.isAiry ? Icons.settings_outlined : Icons.settings_rounded,
            size: isStomp ? 18 : 22,
            color: t.isAiry
                ? airyInk
                : (t.style.isClassic ? context.textSecondary : t.ink),
          ),
          tooltip: S.tr('课表设置'),
          onPressed: _openCourseSettings,
        ),
      ],
    );
    if (t.isAiry) {
      final date = monday.add(Duration(days: now.weekday - 1));
      final week = _selectedWeek > CourseStorage.weekCountCache
          ? S.tr('学期末')
          : S.trArgs('第{n}周', {'n': _selectedWeek});
      final day = S.tr(courseDayLabels[date.weekday - 1]);
      final label = date.year == now.year
          ? S.trArgs('{m}月{d}日', {'m': date.month, 'd': date.day})
          : '${date.year}/${date.month}/${date.day}';
      return Container(
        margin: hasBgImg ? const EdgeInsets.fromLTRB(10, 4, 10, 6) : null,
        padding: EdgeInsets.fromLTRB(hasBgImg ? 12 : 16, 2, 8, 6),
        decoration: !hasBgImg
            ? null
            : BoxDecoration(
                color: _topPanelColor(surfaceColor),
                borderRadius: AppTheme.radiusMdAll,
              ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Expanded(
              child: Semantics(
                button: true,
                child: InkWell(
                  key: const ValueKey('course-week-picker'),
                  borderRadius: AppTheme.radiusSmAll,
                  onTap: () => dates.pickWeek(context),
                  child: SizedBox(
                    height: 44,
                    child: FittedBox(
                      alignment: Alignment.centerLeft,
                      fit: BoxFit.scaleDown,
                      child: Row(children: [
                        Text(week,
                            style: TextStyle(
                                fontSize: 23,
                                fontWeight: FontWeight.w800,
                                color: airyInk)),
                        const SizedBox(width: 3),
                        Icon(Icons.keyboard_arrow_down_rounded,
                            size: 22, color: airyInk),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
            actions,
          ]),
          Row(children: [
            Flexible(flex: 5, child: _buildTableChip(t.actionInk)),
            const SizedBox(width: 8),
            Flexible(
              flex: 3,
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    S.trArgs(
                        DateUtils.isSameDay(now, date)
                            ? '今日 {n} 门'
                            : '当天 {n} 门',
                        {'n': todayCount}),
                    style: TextStyle(
                        fontSize: AppTheme.fontSmall,
                        color: airyInk.withValues(alpha: .80)),
                  )),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 6,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text('$label · $day',
                      style: TextStyle(
                          color: airyInk.withValues(alpha: .80),
                          fontSize: AppTheme.fontSmall)),
                ),
              ),
            ),
          ]),
          if (_courses.isNotEmpty && !_hintDismissed)
            Align(
                alignment: Alignment.centerRight, child: _courseHint(airyInk)),
        ]),
      );
    }

    final Widget headerContent =
        Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(
            child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${now.year}/${now.month}/${now.day}',
                    style: TextStyle(
                      fontSize: AppTheme.fontTitle,
                      fontWeight: isStomp
                          ? FontWeight.w900
                          : (t.style == AppDesignStyle.native
                              ? FontWeight.w600
                              : FontWeight.bold),
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: isStomp && !t.isDark
                          ? DesignTokens.stompboxInk
                          : context.textPrimary,
                    ),
                  ),
                ))),
        actions,
      ]),
      Row(children: [
        Flexible(child: _buildTableChip(headerInk)),
        const SizedBox(width: 8),
        if (isStomp)
          StompboxSticker(
            text: S.trArgs('今日 {n} 门', {'n': todayCount}),
            color: DesignTokens.stompboxGreen,
            angleDegrees: -2.5,
            fontSize: 9.5,
          )
        else if (t.style == AppDesignStyle.lilacBento)
          LilacBentoPill(
            label: S.trArgs('今日 {n} 门', {'n': todayCount}),
            fillColor: LilacBentoPalette.lime,
            height: 22,
          )
        else if (t.style == AppDesignStyle.stubClub)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: StubClubPalette.mustard,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: StubClubPalette.ink, width: 1.3),
            ),
            child: Text(
              S.trArgs('今日 {n} 门', {'n': todayCount}),
              style: const TextStyle(
                fontSize: AppTheme.fontCaption,
                fontWeight: FontWeight.w800,
                color: StubClubPalette.ink,
              ),
            ),
          )
        else if (t.style == AppDesignStyle.bisqueDrip)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: DesignTokens.bisquePersimmon,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              S.trArgs('今日 {n} 门', {'n': todayCount}),
              style: const TextStyle(
                fontSize: AppTheme.fontCaption,
                fontWeight: FontWeight.w700,
                color: DesignTokens.bisqueCream,
              ),
            ),
          )
        else if (t.isNativeChrome)
          LiquidChromeMetalBox(
            tone: LiquidChromeMetalTone.solid,
            borderRadius: 999,
            elevated: false,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            child: Text(
              S.trArgs('今日 {n} 门', {'n': todayCount}),
              style: const TextStyle(
                fontSize: AppTheme.fontCaption,
                fontWeight: FontWeight.w700,
                color: LiquidChromePalette.rimBright,
              ),
            ),
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: t.style == AppDesignStyle.native
                  ? t.ctaFill
                  : (t.style == AppDesignStyle.evenKeel
                      ? null
                      : headerInk.withValues(alpha: 0.1)),
              gradient: t.style == AppDesignStyle.evenKeel
                  ? const LinearGradient(
                      colors: [
                        TieDyePalette.indigo,
                        TieDyePalette.magenta,
                      ],
                    )
                  : null,
              borderRadius: BorderRadius.circular(
                t.style.isClassic ? AppTheme.radiusSm : 999,
              ),
            ),
            child: Text(
              S.trArgs('今日 {n} 门', {'n': todayCount}),
              style: TextStyle(
                fontSize: AppTheme.fontCaption,
                fontWeight: FontWeight.w600,
                color: t.style == AppDesignStyle.native
                    ? t.ctaForeground
                    : (t.style == AppDesignStyle.evenKeel
                        ? Colors.white
                        : headerInk),
              ),
            ),
          ),
        if (_courses.isNotEmpty && !_hintDismissed) ...[
          const SizedBox(width: 6),
          Flexible(child: _courseHint(headerInk)),
        ],
      ]),
    ]);

    if (t.isNativeGlass) {
      return LiquidGlassSurface(
        variant: LiquidGlassVariant.regular,
        borderRadius: t.radiusMd,
        margin: const EdgeInsets.fromLTRB(10, 4, 10, 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        child: headerContent,
      );
    }
    if (t.isNativeChrome) {
      return LiquidChromeSurface(
        elevated: true,
        // 课表头部只悬浮在静态课表底图（或已缓存的氛围底图）上。
        preferAtmosphereCache: true,
        borderRadius: t.radiusMd,
        margin: const EdgeInsets.fromLTRB(10, 4, 10, 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        child: headerContent,
      );
    }

    if (t.style == AppDesignStyle.evenKeel) {
      return TieDyePatchworkCard(
        radius: t.radiusMd,
        patchIndex: 2,
        margin: const EdgeInsets.fromLTRB(10, 4, 10, 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        child: headerContent,
      );
    }

    if (t.style == AppDesignStyle.bisqueDrip) {
      return BisqueDripCard(
        radius: t.radiusMd,
        margin: const EdgeInsets.fromLTRB(10, 4, 10, 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        child: headerContent,
      );
    }

    return Container(
      margin: EdgeInsets.fromLTRB(10, 4, 10 + stompOff, 6 + stompOff),
      padding: EdgeInsets.symmetric(
        horizontal: t.style.isClassic ? 12 : 14,
        vertical: 5,
      ),
      decoration: headerDecoration,
      child: headerContent,
    );
  }
}

/// FNV-1a 32 位稳定哈希：Dart 的 `String.hashCode` 不保证跨进程稳定，
/// 用它生成课程 id 会让重启后重复导入变成两门课。
String _stableTextHash(String source) {
  var hash = 0x811c9dc5;
  for (final unit in source.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

String _courseBase(String name, String className, String year, String term) =>
    '${name.trim()}|${className.trim()}|${year.trim()}|${term.trim()}';

/// 图片识别进行中的等待弹窗。
///
/// 识别走服务端（上传 → 识别 → 解析），正常要几秒；期间如果只靠顶栏小圈转，
/// 用户容易以为没点上。这里给一句明确的「正在识别」并把交互挡住。
class _OcrBusyDialog extends StatelessWidget {
  const _OcrBusyDialog();

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: context.cardColor,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          side: BorderSide(color: AppTheme.cardStrokeColor(context.isDark)),
        ),
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                valueColor: AlwaysStoppedAnimation(context.actionColor),
              ),
            ),
            const SizedBox(width: 14),
            Flexible(
              child: Text(
                S.tr('正在识别课表，请不要离开'),
                style: TextStyle(
                    fontSize: AppTheme.fontBody, color: context.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
