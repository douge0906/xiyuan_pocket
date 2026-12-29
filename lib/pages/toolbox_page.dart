import 'package:flutter/material.dart';
import '../app.dart';
import '../models/service_group.dart';
import '../models/tool_model.dart';
import '../services/app_locale.dart';
import '../services/service_catalog.dart';
import '../services/ui_prefs.dart';
import '../services/current_tab.dart';
import '../services/dorm_service.dart';
import '../services/storage_service.dart';
import '../services/tool_navigator.dart';
import '../services/tool_usage_storage.dart';
import '../theme/app_theme.dart';
import '../widgets/balance_cards.dart';
import '../widgets/deer_art.dart';
import '../widgets/empty_state_art.dart';
import '../widgets/liquid_chrome.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/app_card.dart';
import '../widgets/service_entry.dart';
import '../widgets/tie_dye_patchwork.dart';
import '../widgets/service_intro_overlay.dart';
import '../widgets/coach_tip.dart';
import '../widgets/service_tile.dart';
import '../widgets/state_views.dart';
import '../widgets/style_chrome.dart';
import 'balance_detail_pages.dart';
import 'service_settings_page.dart';

/// 服务页：顶部居中标题，竖列卡片展示校园服务。
///
/// ⚠️ 这里仅保留**客户端能独立完成**的服务（服务清单见 service_catalog.dart）。
///
/// 两种形态（2026-11-25 用户 m11197）：
/// - **单列平铺**（默认，跟历史版本一致）：一行一个服务，图标 + 名称 + 箭头。
/// - **按用途分组**：四块两列格子。这是「值得保留但应该让用户自己选」的形态，
///   所以开关放在服务管理页，默认关。
///
/// 收藏与排序对两种形态都生效：收藏钉在最上面；排序可选手动或按使用次数。
class ToolboxPage extends StatefulWidget {
  const ToolboxPage({super.key});

  static Future<void> openWidgetTool(
      BuildContext context, String target, int slot) async {
    if (target == 'card') {
      final balance = await DormService.loadCardCache();
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => CardBalancePage(balance: balance)),
      );
    } else if (target == 'exam') {
      await ToolNavigator.open(context, 'exam_query');
    } else if (target == 'countdown') {
      await ToolNavigator.open(context, 'countdown', arguments: slot);
    }
  }

  @override
  State<ToolboxPage> createState() => _ToolboxPageState();
}

class _ToolboxPageState extends State<ToolboxPage> {
  /// 被用户隐藏的服务 id（来自服务管理页）。
  List<String> _hidden = [];

  /// 收藏的服务 id：钉在列表最上面。
  List<String> _favorites = [];

  /// 是否按用途分组（默认 false = 原样的单列平铺）。
  bool _grouped = false;
  bool _layoutReady = false;
  bool _savingLayout = false;

  /// 'manual' 用用户拖出来的 _order；'usage' 按使用次数。
  String _sortMode = 'manual';

  /// 使用次数（只在 'usage' 模式下读）。
  Map<String, int> _counts = const {};

  /// 用户拖出来的服务顺序（2026-11-03）。空 = 从未排过，按 mainServices 原序。
  List<String> _order = [];

  /// 「新功能叠层卡片」要介绍的服务；空 = 不展示。
  List<ToolModel> _introTools = const [];

  /// 卡片被滑掉时的计数：让对应格子亮一下（值是第几次，变化即重放动画）。
  final Map<String, int> _pulse = <String, int>{};

  /// 服务搜索：服务从 12 个继续增长后，翻列表找东西开始变慢。
  final TextEditingController _searchCtl = TextEditingController();
  String _query = '';

  // 2026-11-27 第二次改：取消「只介绍新增服务」那条线。
  // 用户的判断是：第一次就该把每个服务都过一遍，由本人决定要不要留着 ——
  // 这正是「服务管理」里关掉某个入口的代价最低的时机。
  // 判据只剩一个：这一条有没有被决定过（`service_decided_v1`）。
  // 决定过的永远不再出现；没决定过的，不管新旧，一次轮一遍。

  @override
  void initState() {
    super.initState();
    _loadAll();
    // 2026-11-04：桌面「倒数日」组件点击 → route() 置位 → 切到本页 → 这里消费。
    // 必须挂在 CurrentTab 而不是 initState：App 启动会预热所有 Tab，
    // 预热阶段就把页面推出来，用户还没看到服务页就被弹一脸。
    _unsubEntered = CurrentTab.addListener(_onEntered);
    // 首帧后再问一次要不要弹新功能卡片：启动时停在服务页也算一次「看到」。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_canIntroduce || _openingWidget) return;
      _maybeShowIntro();
    });
  }

  void Function()? _unsubEntered;

  @override
  void dispose() {
    _unsubEntered?.call();
    _searchCtl.dispose();
    super.dispose();
  }

  /// 用户真正切到服务页 → 消费桌面组件的一次性信号。
  ///
  /// 2026-11-05（用户 m24495 #2/#3）：从只有「倒数日」扩成三类 ——
  /// 倒数日 / 考试查询 / 一卡通详情。三条都用同一个 post-frame 通道，
  /// 优先级按 exam > card > countdown（同一次点击只会置一个）。
  void _onEntered(NavPageRef page) {
    if (page != NavPageRef.service || !mounted) return;
    // 服务管理也可从应用设置进入，保活的服务页需要读取最新的排序与收藏。
    final refresh = _loadAll();
    final openExam = AppTabs.pendingOpenExam;
    final openCard = AppTabs.pendingOpenCard;
    final openCountdown = AppTabs.pendingOpenCountdown;
    if (!openExam && !openCard && !openCountdown) {
      refresh.then((_) => _maybeShowIntro());
      return;
    }
    _openingWidget = true;
    final slot = AppTabs.pendingCountdownSlot;
    AppTabs.pendingOpenExam = false;
    AppTabs.pendingOpenCard = false;
    AppTabs.pendingOpenCountdown = false;
    AppTabs.pendingCountdownSlot = -1;
    // 延后一帧：此刻正是 Tab 切换那一帧，直接 push 会和 setState 打架
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await ToolboxPage.openWidgetTool(context,
            openExam ? 'exam' : (openCard ? 'card' : 'countdown'), slot);
      } finally {
        _openingWidget = false;
        if (_canIntroduce) _maybeShowIntro();
      }
    });
  }

  Future<void> _loadAll() async {
    final hidden = await StorageService.loadHiddenServices();
    final order = await StorageService.loadServiceOrder();
    final favorites = await StorageService.loadFavoriteServices();
    final grouped = await StorageService.loadServicesGrouped();
    final sortMode = await StorageService.loadServiceSortMode();
    // 按使用次数排序时要用它。
    final counts = await ToolUsageStorage.loadCounts();
    if (!mounted) return;
    setState(() {
      _hidden = hidden;
      _order = order;
      _favorites = favorites;
      _grouped = grouped;
      _layoutReady = true;
      _sortMode = sortMode;
      _counts = counts;
    });
  }

  /// 全量服务，按「用户顺序 → 使用次数 → 收藏置顶」三层排好。
  ///
  /// 注意收藏放在最后一步：它不是排序规则，是「钉住」——所以两种排序模式下
  /// 收藏都必须在最上面，且收藏内部保持前一层的相对顺序。
  List<ToolModel> get _sortedTools {
    var list = List<ToolModel>.of(mainServices);

    // ① 用户手拖的顺序（与服务管理页同一套合并规则）。
    if (_order.isNotEmpty) {
      final byId = <String, ToolModel>{for (final t in mainServices) t.id: t};
      final merged = <ToolModel>[];
      for (final id in _order) {
        final t = byId.remove(id);
        if (t != null) merged.add(t);
      }
      merged.addAll(mainServices.where((t) => byId.containsKey(t.id)));
      list = merged;
    }

    // ② 按使用次数：次数降序，同次数保持 ① 的顺序（稳定）。
    if (_sortMode == 'usage') {
      final indexed = list.indexed.toList();
      indexed.sort((a, b) {
        final ca = _counts[a.$2.id] ?? 0;
        final cb = _counts[b.$2.id] ?? 0;
        if (ca != cb) return cb.compareTo(ca);
        return a.$1.compareTo(b.$1);
      });
      list = [for (final item in indexed) item.$2];
    }

    // ③ 收藏置顶。
    if (_favorites.isNotEmpty) {
      final fav = <ToolModel>[];
      final rest = <ToolModel>[];
      for (final t in list) {
        (_favorites.contains(t.id) ? fav : rest).add(t);
      }
      list = [...fav, ...rest];
    }
    return list;
  }

  /// 可见服务（服务清单唯一数据源见 service_catalog.dart）。
  List<ToolModel> get _visibleTools =>
      _sortedTools.where((t) => !_hidden.contains(t.id)).toList();

  /// 搜索结果：服务名或 id 命中即可（id 方便记住英文标识的人）。
  List<ToolModel> _search(List<ToolModel> tools) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return tools;
    return tools
        .where((t) =>
            t.name.toLowerCase().contains(q) || t.id.toLowerCase().contains(q))
        .toList();
  }

  /// 分组形态下按用途切桶；收藏单独一块，不重复出现在用途分组里。
  ///
  /// group 写错（比如新增服务忘了填）时兜到最后一组而不是丢弃 —— 丢了的话
  /// 用户在服务页就再也找不到它了。
  Map<String, List<ToolModel>> _groupOf(List<ToolModel> tools) {
    final out = <String, List<ToolModel>>{
      for (final g in ServiceGroup.order) g: <ToolModel>[],
    };
    for (final t in tools) {
      if (_favorites.contains(t.id)) continue;
      final bucket = out[t.group] ?? out[ServiceGroup.campus]!;
      bucket.add(t);
    }
    return out;
  }

  Future<void> _openServiceSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ServiceSettingsPage(
          hidden: _hidden,
          favorites: _favorites,
          grouped: _grouped,
          sortMode: _sortMode,
        ),
      ),
    );
    await _loadAll();
  }

  /// 决定要不要弹「新功能」叠层卡片。
  ///
  /// 只在这个页面**真正被看到**之后才弹（见 [_onEntered] / 首帧回调），
  /// 因为 App 启动会把五个 Tab 全建出来，预热阶段弹就是弹给空气看。
  bool _openingWidget = false;
  bool _introBusy = false;
  bool get _canIntroduce =>
      mounted &&
      CurrentTab.current == NavPageRef.service &&
      ModalRoute.of(context)?.isCurrent == true;

  Future<void> _maybeShowIntro() async {
    if (!_canIntroduce ||
        _openingWidget ||
        _introBusy ||
        _introTools.isNotEmpty) {
      return;
    }
    _introBusy = true;
    try {
      await _runIntro();
    } finally {
      _introBusy = false;
    }
  }

  Future<void> _runIntro() async {
    // 第一次进服务页：先让用户选展示样式（列表 / 分类），再逐张介绍功能卡。
    if (!await StorageService.loadServiceLayoutChosen()) {
      if (!_canIntroduce) return;
      await _chooseServiceLayout();
      if (!_canIntroduce) return;
    }
    final decided = await StorageService.loadServiceDecided();
    if (!_canIntroduce) return;
    // 2026-12-08 用户更正：首次进入不要把服务预启用。
    // 全部当成「未处理」并默认隐藏；卡片里选一个才启用一个，
    // 「一键加入全部」则一次全启用。
    if (!await StorageService.loadServiceDecidedSeeded()) {
      final hidden = await ServiceSettingsPage.managedHidden();
      await StorageService.saveHiddenServices(hidden);
      await StorageService.saveServiceDecidedSeeded();
      if (!mounted) return;
      setState(() => _hidden = hidden);
    }
    final tools = <ToolModel>[
      for (final t in mainServices)
        if (!decided.contains(t.id)) t,
    ];
    if (tools.isEmpty || !_canIntroduce) return;
    setState(() => _introTools = tools);
  }

  /// 首次进入服务页的样式选择：竖向列表 / 功能分类。
  ///
  /// 选完写 [StorageService.saveServicesGrouped] + 一个「已选过」标记，
  /// 以后不再弹；想换可以在「服务管理」里切。
  Future<void> _chooseServiceLayout() async {
    final route = DialogRoute<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        // 平板/桌面别把两张样式卡拉得太宽，最宽 420。
        final width = MediaQuery.sizeOf(ctx).width;
        final inset = width > 468 ? (width - 420) / 2 : 24.0;
        return PopScope(
          canPop: false,
          child: Dialog(
            clipBehavior: Clip.antiAlias,
            backgroundColor: ctx.surfaceColor,
            insetPadding: EdgeInsets.symmetric(horizontal: inset),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              side: BorderSide(color: ctx.borderColor),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text(
                      S.tr('服务页怎么排？'),
                      style: TextStyle(
                        fontSize: AppTheme.fontHeading,
                        fontWeight: FontWeight.w700,
                        color: ctx.textPrimary,
                      ),
                    )),
                    IconButton(
                      tooltip: S.tr('关闭'),
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  Text(
                    S.tr('先选一种，之后可以在「服务管理」里随时切换。'),
                    style: TextStyle(
                      fontSize: AppTheme.fontSmall,
                      color: ctx.textTertiary,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _layoutOption(
                          ctx,
                          grouped: false,
                          title: S.tr('竖向列表'),
                          desc: S.tr('一行一个服务，从上往下滑'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _layoutOption(
                          ctx,
                          grouped: true,
                          title: S.tr('功能分类'),
                          desc: S.tr('按用途分块，两列格子'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    final chosen = await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    if (mounted) await _setLayout(chosen ?? _grouped);
  }

  Future<void> _setLayout(bool grouped) async {
    if (_savingLayout) return;
    setState(() => _savingLayout = true);
    try {
      await StorageService.saveServicesGrouped(grouped);
      await StorageService.saveServiceLayoutChosen();
      if (mounted) setState(() => _grouped = grouped);
    } catch (_) {
      _showSaveError();
    } finally {
      if (mounted) setState(() => _savingLayout = false);
    }
  }

  void _showSaveError() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.tr('保存失败，请重试'))),
    );
  }

  /// 一张可点的样式卡：上面是迷你示意，下面只有名字和一句说明。
  ///
  /// 用户 2026-12-09 的要求是「简约地展示出两样式的形态，而不是文字式选择」，
  /// 所以图形是主体，文字退到辅助位置。
  Widget _layoutOption(
    BuildContext ctx, {
    required bool grouped,
    required String title,
    required String desc,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusLg),
      onTap: () {
        if (ModalRoute.of(ctx)?.isCurrent == true) {
          Navigator.of(ctx).pop(grouped);
        }
      },
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: ctx.surfaceColor,
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          border: Border.all(color: ctx.borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 116,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: ctx.scaffoldColor,
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              ),
              child: grouped ? _mockGrouped(ctx) : _mockList(ctx),
            ),
            const SizedBox(height: 10),
            Text(title,
                style: TextStyle(
                  fontSize: AppTheme.fontTitle,
                  fontWeight: FontWeight.w600,
                  color: ctx.textPrimary,
                )),
            const SizedBox(height: 2),
            Text(desc,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTheme.fontCaption,
                  color: ctx.textTertiary,
                )),
          ],
        ),
      ),
    );
  }

  /// 竖向列表的形态：一行一个，左侧小圆点 + 一条内容线。
  Widget _mockList(BuildContext ctx) {
    Widget row({bool accent = false}) {
      final color = accent ? AppTheme.primaryColor : ctx.textTertiary;
      return Container(
        height: 18,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: accent
              ? AppTheme.primaryColor.withValues(alpha: ctx.isDark ? .22 : .10)
              : ctx.surfaceColor,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: accent
                ? AppTheme.primaryColor.withValues(alpha: .35)
                : ctx.borderColor,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: color.withValues(alpha: accent ? 1 : .5),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Container(
                height: 4,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [row(accent: true), row(), row(), row()],
    );
  }

  /// 功能分类的形态：分组标题 + 两/三列格子。
  Widget _mockGrouped(BuildContext ctx) {
    Widget label(double w) => Container(
          width: w,
          height: 4,
          decoration: BoxDecoration(
            color: ctx.textTertiary.withValues(alpha: .5),
            borderRadius: BorderRadius.circular(2),
          ),
        );

    Widget cell({bool accent = false}) {
      final color = accent ? AppTheme.primaryColor : ctx.textTertiary;
      return Container(
        decoration: BoxDecoration(
          color: accent
              ? AppTheme.primaryColor.withValues(alpha: ctx.isDark ? .22 : .10)
              : ctx.surfaceColor,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: accent
                ? AppTheme.primaryColor.withValues(alpha: .35)
                : ctx.borderColor,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            Icon(accent ? Icons.calendar_today_outlined : Icons.layers_outlined,
                size: 9, color: color),
            const SizedBox(width: 3),
            Expanded(
              child: Container(
                height: 3,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .5),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        label(34),
        const SizedBox(height: 6),
        Expanded(
          child: Row(
            children: [
              Expanded(child: cell(accent: true)),
              const SizedBox(width: 6),
              Expanded(child: cell()),
            ],
          ),
        ),
        const SizedBox(height: 10),
        label(24),
        const SizedBox(height: 6),
        Expanded(
          child: Row(
            children: [
              Expanded(child: cell()),
              const SizedBox(width: 6),
              Expanded(child: cell()),
            ],
          ),
        ),
      ],
    );
  }

  /// 用户在叠层卡片上做了决定：左滑/「启用」= 保留，右滑/「不启用」= 隐藏。
  ///
  /// 这里直接改 `_hidden` —— 它和服务设置页的开关是同一份数据，
  /// 所以「服务页滑一下」和「去设置里关掉」是等价操作，不会互相打架。
  Future<void> _onIntroDecided(ToolModel tool, bool enabled) async {
    final decided = await StorageService.loadServiceDecided();
    decided.add(tool.id);
    await StorageService.saveServiceDecided(decided);

    final hidden = List<String>.of(_hidden);
    if (enabled) {
      hidden.remove(tool.id);
    } else if (!hidden.contains(tool.id)) {
      hidden.add(tool.id);
    }
    await StorageService.saveHiddenServices(hidden);

    if (!mounted) return;
    setState(() {
      _hidden = hidden;
      _introTools = _introTools.where((t) => t.id != tool.id).toList();
      if (enabled) _pulse[tool.id] = (_pulse[tool.id] ?? 0) + 1;
    });
  }

  /// 「一键加入」：把还在排队的所有服务直接启用，不再逐张滑。
  Future<void> _onIntroAcceptAll() async {
    final pending = List<ToolModel>.of(_introTools);
    if (pending.isEmpty) return;
    final decided = await StorageService.loadServiceDecided();
    decided.addAll(pending.map((t) => t.id));
    await StorageService.saveServiceDecided(decided);

    final hidden = List<String>.of(_hidden)
      ..removeWhere((id) => pending.any((t) => t.id == id));
    await StorageService.saveHiddenServices(hidden);

    if (!mounted) return;
    setState(() {
      _hidden = hidden;
      for (final t in pending) {
        _pulse[t.id] = (_pulse[t.id] ?? 0) + 1;
      }
      _introTools = const [];
    });
  }

  Future<void> _finishIntro() async {
    // 兼容上一版留下的键：写一次就不再写，读的地方已经删了。
    if (!mounted) return;
    setState(() => _introTools = const []);
  }

  @override
  Widget build(BuildContext context) {
    final tools = _visibleTools;
    final shown = _search(tools);
    final favorites = shown.where((t) => _favorites.contains(t.id)).toList();
    return Scaffold(
      // 🔴 2026-11-04 审查 P1：这里原来写死 `isDark ? scaffoldDark : 0xFFF5F6F8`。
      //    用户在「外观 → 背景色」里选了米黄 / 淡蓝 / 石墨 / 冷灰之后，首页、
      //    消息、课表、我的、以及全部设置子页都跟着变了，唯独「服务」页永远
      //    是那块灰 —— 切 Tab 时是一道明显的色带，看起来像设置没生效。
      //    `context.scaffoldColor` 会读 backgroundNotifier / backgroundDarkNotifier。
      backgroundColor: context.scaffoldColor,
      body: StyleAtmosphereBackdrop(
        child: Stack(
          children: [
            SafeArea(
              child: Column(
                children: [
                  _serviceHeader(tools.length, favorites.length, shown.length),
                  _searchBar(),
                  Expanded(
                    child: _results(tools, shown, favorites),
                  ),
                ],
              ),
            ),
            if (_introTools.isNotEmpty)
              GuideLayer(
                child: ServiceIntroOverlay(
                  tools: _introTools,
                  onDecided: _onIntroDecided,
                  onAcceptAll: _onIntroAcceptAll,
                  onFinished: _finishIntro,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _results(
      List<ToolModel> tools, List<ToolModel> shown, List<ToolModel> favorites) {
    if (tools.isEmpty) return _emptyScroll();
    final airy = context.tokens.isAiry;
    final searching = _query.trim().isNotEmpty;
    if (!airy) {
      if (shown.isEmpty) return _noMatch();
      if (searching) return _searchResults(shown);
      if (!_grouped) return _flatList(shown);
    }
    // 两种形态复用余额组件。搜索时仅收起，避免切换布局重复请求。
    final side = airy ? 16.0 : 20.0;
    return ListView(
      padding: EdgeInsets.fromLTRB(side, 0, side, 24),
      children: [
        Visibility(
          visible: !searching,
          maintainState: true,
          child: const Padding(
            padding: EdgeInsets.only(bottom: 14),
            child: BalanceCardsSection(),
          ),
        ),
        if (shown.isEmpty)
          _searchEmpty()
        else if (_grouped)
          ..._groups(shown, favorites)
        else
          _serviceRows(shown),
      ],
    );
  }

  Widget _serviceHeader(int count, int favorites, int matches) {
    final searching = _query.trim().isNotEmpty;
    final compact = MediaQuery.sizeOf(context).height < 480;
    final subtitle = searching
        ? S.trArgs('{n} 个结果', {'n': matches})
        : S.trArgs('{n} 项服务', {'n': count});
    return Padding(
      padding: EdgeInsets.fromLTRB(context.tokens.isAiry ? 16 : 22, 6, 8, 6),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(S.tr('服务'),
                  style: TextStyle(
                    fontSize: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    color: context.textPrimary,
                  )),
              if (!compact)
                DefaultTextStyle(
                  style: Theme.of(context).textTheme.bodySmall!.copyWith(
                      fontSize: AppTheme.fontSmall,
                      color: context.textSecondary),
                  child: Wrap(
                    spacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(subtitle),
                      if (!searching && favorites > 0)
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.star_rounded,
                              size: 16, color: context.warningColor),
                          const SizedBox(width: 2),
                          Flexible(
                              child:
                                  Text(S.trArgs('{n} 项收藏', {'n': favorites}))),
                        ]),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (!compact)
          Visibility(
            visible: matches > 0,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: CampusDeer(CampusScene.services,
                width:
                    (MediaQuery.sizeOf(context).width * .29).clamp(0.0, 116.0)),
          ),
        _buildManageActionButton(context),
      ]),
    );
  }

  Widget _buildManageActionButton(BuildContext context) {
    final t = context.tokens;
    if (t.style == AppDesignStyle.stompboxGig) {
      final borderColor =
          t.isDark ? const Color(0xFFF4F0E4) : DesignTokens.stompboxInk;
      return Padding(
        padding: const EdgeInsets.only(right: 12, bottom: 3),
        child: GestureDetector(
          onTap: _openServiceSettings,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: t.surface,
              border: Border.all(color: borderColor, width: 2.2),
              boxShadow: [
                BoxShadow(
                  color: borderColor,
                  offset: const Offset(2.5, 2.5),
                  blurRadius: 0,
                ),
              ],
            ),
            child: Icon(Icons.tune_rounded, size: 19, color: t.ink),
          ),
        ),
      );
    }
    if (t.isNativeGlass) {
      return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: LiquidGlassInteractive(
          onTap: _openServiceSettings,
          growPx: 7.0,
          builder: (context, pointerNorm, pressStrength) => LiquidGlassSurface(
            variant: LiquidGlassVariant.clear,
            preferAtmosphereCache: true,
            borderRadius: 999,
            width: 40,
            height: 40,
            pointerNorm: pointerNorm,
            pressStrength: pressStrength,
            child: Center(
              child: Icon(Icons.tune_rounded, size: 19, color: t.ink),
            ),
          ),
        ),
      );
    }
    if (t.isNativeChrome) {
      return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: LiquidChromeMetalButton(
          onTap: _openServiceSettings,
          tooltip: S.tr('服务管理'),
          tone: LiquidChromeMetalTone.silver,
          borderRadius: 999,
          width: 38,
          height: 38,
          padding: EdgeInsets.zero,
          child: Icon(Icons.tune_rounded, size: 19, color: t.ink),
        ),
      );
    }
    if (t.style == AppDesignStyle.evenKeel) {
      return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: GestureDetector(
          onTap: _openServiceSettings,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [TieDyePalette.cerulean, TieDyePalette.magenta],
              ),
              boxShadow: [
                BoxShadow(
                  color: TieDyePalette.magenta.withValues(alpha: 0.30),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child:
                const Icon(Icons.tune_rounded, size: 19, color: Colors.white),
          ),
        ),
      );
    }
    return IconButton(
      onPressed: _openServiceSettings,
      tooltip: S.tr('服务管理'),
      iconSize: 22,
      icon: Icon(Icons.tune_rounded, color: context.textSecondary),
    );
  }

  /// 默认形态：单列平铺（历史版本的样子）。
  Widget _flatList(List<ToolModel> tools) {
    return BackdropGroup(
        child: ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), // v1.7.1 统一页面边距：原 18
      itemCount: tools.length + 1,
      itemBuilder: (context, index) {
        // 第 0 项：一卡通 / 电费余额
        if (index == 0) {
          return const Padding(
            padding: EdgeInsets.only(bottom: 14),
            child: BalanceCardsSection(),
          );
        }
        final tool = tools[index - 1];
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          // 刚在卡片里点「启用」的服务，从上方 8px 淡入归位：
          // 让「它确实回到列表里了」这件事看得见。
          child: _TileEnter(
            key: ValueKey<String>('tile-${tool.id}-${_pulse[tool.id] ?? 0}'),
            child: ServiceTile(
              tool: tool,
              favorite: _favorites.contains(tool.id),
              onTap: () => _onTap(context, tool),
            ),
          ),
        );
      },
    ));
  }

  Widget _serviceRows(List<ToolModel> tools) => AppCard(
        key: const ValueKey('service-rows'),
        clipBehavior: Clip.antiAlias,
        radius: AppTheme.radiusLg,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              for (final tool in tools) ...[
                if (tool != tools.first)
                  Divider(
                      height: 1,
                      indent: 60,
                      endIndent: 16,
                      color: context.borderColor),
                _serviceItem(tool, listMode: true),
              ],
            ],
          ),
        ),
      );

  List<Widget> _groups(List<ToolModel> tools, List<ToolModel> favorites) {
    final groups = _groupOf(tools);
    return [
      if (favorites.isNotEmpty) ...[
        _groupHeader(S.tr('我的收藏'), Icons.star_rounded, favorites.length),
        _grid(favorites),
        const SizedBox(height: 16),
      ],
      for (final g in ServiceGroup.order)
        if (groups[g]!.isNotEmpty) ...[
          _groupHeader(S.tr(ServiceGroup.titleOf(g)), ServiceGroup.iconOf(g),
              groups[g]!.length),
          _grid(groups[g]!, patch: ServiceGroup.order.indexOf(g) + 1),
          const SizedBox(height: 16),
        ],
    ];
  }

  Widget _groupHeader(String title, IconData icon, int count) => Padding(
        padding: const EdgeInsets.only(bottom: 9, left: 2),
        child: Row(children: [
          Icon(icon,
              size: 18,
              color: icon == Icons.star_rounded
                  ? context.warningColor
                  : context.actionColor),
          const SizedBox(width: 6),
          Flexible(
              child: Text(title,
                  style: TextStyle(
                    fontSize: context.tokens.isAiry
                        ? AppTheme.fontBody + 1
                        : AppTheme.fontTitle,
                    fontWeight: FontWeight.w700,
                    color: context.textPrimary,
                  ))),
          if (context.tokens.isAiry)
            Padding(
              padding: const EdgeInsets.only(left: 7),
              child: Text('$count',
                  style: TextStyle(
                      color: context.textSecondary,
                      fontSize: AppTheme.fontSmall)),
            ),
        ]),
      );

  Widget _grid(List<ToolModel> tools, {int patch = 0}) {
    return LayoutBuilder(builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(AppTheme.fontBody);
      final columns = constraints.maxWidth >= 2 * (64 + 5 * scale) ? 2 : 1;
      final t = context.tokens;
      final line = BorderSide(
        color: t.useHardShadow ? t.cardStrokeColor : context.borderColor,
        width: t.useHardShadow ? t.smallBorderWidth : 1,
      );
      final singleLast = t.isAiry && columns == 2 && tools.length.isOdd;
      final end = singleLast ? tools.length - 1 : tools.length;
      final grid = Table(
        border: TableBorder(horizontalInside: line, verticalInside: line),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          for (var offset = 0; offset < end; offset += columns)
            TableRow(children: [
              for (var index = offset; index < offset + columns; index++)
                if (index < tools.length)
                  _serviceItem(tools[index])
                else
                  const SizedBox.shrink(),
            ]),
        ],
      );
      return AppCard(
        key: ValueKey('service-group-$patch'),
        radius: AppTheme.radiusLg,
        patchIndex: patch,
        bordered: t.style.isClassic && !t.isAiry,
        clipBehavior: Clip.antiAlias,
        child: t.style.isClassic
            ? Material(
                type: MaterialType.transparency,
                child: singleLast
                    ? Column(children: [
                        if (end > 0) ...[
                          grid,
                          Divider(height: 1, color: line.color),
                        ],
                        _serviceItem(tools.last),
                      ])
                    : grid,
              )
            : grid,
      );
    });
  }

  Widget _serviceItem(ToolModel tool, {bool listMode = false}) => _TileEnter(
        key: ValueKey<String>(
            '${listMode ? 'tile' : 'grid'}-${tool.id}-${_pulse[tool.id] ?? 0}'),
        child: ServiceEntry(
          tool: tool,
          listMode: listMode,
          favorite: _favorites.contains(tool.id),
          highlightTick: _pulse[tool.id] ?? 0,
          onTap: () => _onTap(context, tool),
          onLongPress: () => _toggleFavorite(tool.id),
        ),
      );

  Future<void> _toggleFavorite(String id) async {
    final before = _favorites;
    final next = List<String>.of(before);
    if (next.contains(id)) {
      next.remove(id);
    } else {
      next.add(id);
    }
    setState(() => _favorites = next);
    try {
      await StorageService.saveFavoriteServices(next);
    } catch (_) {
      if (mounted && identical(_favorites, next)) {
        setState(() => _favorites = before);
      }
      _showSaveError();
    }
  }

  Widget _searchBar() {
    final airy = context.tokens.isAiry;
    final side = airy ? 16.0 : 20.0;
    final field = AppCard(
      radius: AppTheme.radiusMd,
      bordered: context.designStyle.isClassic && !airy,
      child: SizedBox(
          height: MediaQuery.textScalerOf(context).scale(AppTheme.fontBody) +
              (airy ? 34 : 30),
          child: TextField(
            controller: _searchCtl,
            textInputAction: TextInputAction.search,
            onChanged: (v) => setState(() => _query = v),
            style: TextStyle(
              fontSize: AppTheme.fontBody,
              color: context.textPrimary,
            ),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              hintText: S.tr('搜索服务'),
              hintStyle: TextStyle(
                fontSize: AppTheme.fontBody,
                color: context.textTertiary,
              ),
              prefixIcon: Icon(Icons.search_rounded,
                  size: 20, color: context.textTertiary),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: S.tr('清除搜索'),
                      icon: Icon(Icons.close_rounded,
                          size: 18, color: context.textTertiary),
                      onPressed: () {
                        _searchCtl.clear();
                        setState(() => _query = '');
                      },
                    ),
              filled: false,
              contentPadding: const EdgeInsets.symmetric(vertical: 11),
            ),
          )),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(side, 0, side, airy ? 14 : 10),
      child: !airy
          ? field
          : Row(children: [
              Expanded(child: field),
              const SizedBox(width: 10),
              AppCard(
                radius: AppTheme.radiusMd,
                child: IconButton(
                  key: const ValueKey('service-layout-toggle'),
                  tooltip: S.tr(_grouped ? '切换至竖向列表' : '切换至功能分类'),
                  onPressed: _savingLayout || !_layoutReady
                      ? null
                      : () => _setLayout(!_grouped),
                  color: context.actionColor,
                  icon: Icon(
                      _grouped
                          ? Icons.format_list_bulleted_rounded
                          : Icons.grid_view_rounded,
                      size: 21),
                ),
              ),
            ]),
    );
  }

  /// 搜索命中：不再插一卡通余额卡，避免结果被大块内容挤出首屏。
  Widget _searchResults(List<ToolModel> results) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        for (final t in results)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ServiceTile(
              tool: t,
              favorite: _favorites.contains(t.id),
              onTap: () => _onTap(context, t),
            ),
          ),
      ],
    );
  }

  /// 搜索无结果：说清楚为什么空、下一步能做什么。
  Widget _noMatch() => ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [_searchEmpty()],
      );

  Widget _searchEmpty() => EmptyState(
        message: S.trArgs('没有找到「{q}」', {'q': _query.trim()}),
        hint: S.tr('试试服务名里的关键词，比如「成绩」「电费」「课表」。'),
        artVariant: EmptyArtVariant.search,
        action: TextButton(
          onPressed: () {
            _searchCtl.clear();
            setState(() => _query = '');
          },
          child: Text(S.tr('清除搜索')),
        ),
      );

  Widget _emptyScroll() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 14),
          child: BalanceCardsSection(),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
          child: Column(
            children: [
              EmptyArt(
                  variant: EmptyArtVariant.box, color: context.actionColor),
              const SizedBox(height: 12),
              Text(S.tr('所有服务已隐藏'),
                  style: TextStyle(
                      fontSize: AppTheme.fontTitle,
                      color: context.textSecondary)),
              const SizedBox(height: 6),
              Text(S.tr('点右上角设置图标可重新开启'),
                  style: TextStyle(
                      fontSize: AppTheme.fontSmall,
                      color: context.textTertiary)),
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: _openServiceSettings,
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: Text(S.tr('去设置')),
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.primaryColor,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _onTap(BuildContext context, ToolModel tool) async {
    // open 内部会先过「登录闸门」：未登录则下方弹横条并中止跳转
    await ToolNavigator.open(context, tool.id, isCloud: tool.isCloud);
    // 按使用次数排序时，回来要把刚点过的这一下算进去。
    if (!mounted || _sortMode != 'usage') return;
    final counts = await ToolUsageStorage.loadCounts();
    if (!mounted) return;
    setState(() => _counts = counts);
  }
}

/// 单个服务行/格子的入场：220ms 淡入 + 8px 上移归位。
/// 只在「刚启用」那一刻重建（key 里带 pulse 计数），平常滚动不会重播。
class _TileEnter extends StatelessWidget {
  const _TileEnter({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (UiPrefs.motionOff) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, v, c) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, 8 * (1 - v)), child: c),
      ),
      child: child,
    );
  }
}
