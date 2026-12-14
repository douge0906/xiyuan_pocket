import 'package:flutter/material.dart';
import '../app.dart';
import '../models/service_group.dart';
import '../models/tool_model.dart';
import '../services/service_catalog.dart';
import '../services/ui_prefs.dart';
import '../services/current_tab.dart';
import '../services/dorm_service.dart';
import '../services/storage_service.dart';
import '../services/tool_navigator.dart';
import '../services/tool_usage_storage.dart';
import '../theme/app_theme.dart';
import '../services/nav_prefs.dart';
import '../widgets/balance_cards.dart';
import '../widgets/lilac_bento_chrome.dart';
import '../widgets/liquid_chrome.dart';
import '../widgets/service_entry.dart';
import '../widgets/tie_dye_patchwork.dart';
import '../widgets/service_intro_overlay.dart';
import '../widgets/service_tile.dart';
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
      if (!mounted || CurrentTab.current != NavPageRef.service) return;
      _maybeShowIntro();
    });
  }

  void Function()? _unsubEntered;

  @override
  void dispose() {
    _unsubEntered?.call();
    super.dispose();
  }

  /// 用户真正切到服务页 → 消费桌面组件的一次性信号。
  ///
  /// 2026-11-05（用户 m24495 #2/#3）：从只有「倒数日」扩成三类 ——
  /// 倒数日 / 考试查询 / 一卡通详情。三条都用同一个 post-frame 通道，
  /// 优先级按 exam > card > countdown（同一次点击只会置一个）。
  void _onEntered(NavPageRef page) {
    if (page != NavPageRef.service || !mounted) return;
    _maybeShowIntro();
    final openExam = AppTabs.pendingOpenExam;
    final openCard = AppTabs.pendingOpenCard;
    final openCountdown = AppTabs.pendingOpenCountdown;
    if (!openExam && !openCard && !openCountdown) return;
    final slot = AppTabs.pendingCountdownSlot;
    AppTabs.pendingOpenExam = false;
    AppTabs.pendingOpenCard = false;
    AppTabs.pendingOpenCountdown = false;
    AppTabs.pendingCountdownSlot = -1;
    // 延后一帧：此刻正是 Tab 切换那一帧，直接 push 会和 setState 打架
    // （与课表页 _consumePendingSettings 同一处理）。
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (openExam) {
        await ToolNavigator.open(context, 'exam_query');
        return;
      }
      if (openCard) {
        await _openCardDetail();
        return;
      }
      await ToolNavigator.open(context, 'countdown', arguments: slot);
    });
  }

  Future<void> _openCardDetail() async {
    final balance = await DormService.loadCardCache();
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => CardBalancePage(balance: balance)),
    );
  }

  Future<void> _loadAll() async {
    final hidden = await StorageService.loadHiddenServices();
    final order = await StorageService.loadServiceOrder();
    final favorites = await StorageService.loadFavoriteServices();
    final grouped = await StorageService.loadServicesGrouped();
    final sortMode = await StorageService.loadServiceSortMode();
    // 只有按使用次数排序时才去读计数，免得每次进页面都白读一遍 SP。
    final counts =
        sortMode == 'usage' ? await ToolUsageStorage.loadCounts() : const <String, int>{};
    if (!mounted) return;
    setState(() {
      _hidden = hidden;
      _order = order;
      _favorites = favorites;
      _grouped = grouped;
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

  List<ToolModel> get _visibleFavorites =>
      _visibleTools.where((t) => _favorites.contains(t.id)).toList();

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
  Future<void> _maybeShowIntro() async {
    if (!mounted || _introTools.isNotEmpty) return;
    final decided = await StorageService.loadServiceDecided();
    if (!mounted) return;
    final tools = <ToolModel>[
      for (final t in mainServices)
        if (!decided.contains(t.id)) t,
    ];
    if (tools.isEmpty) return;
    setState(() => _introTools = tools);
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

  Future<void> _finishIntro() async {
    // 兼容上一版留下的键：写一次就不再写，读的地方已经删了。
    if (!mounted) return;
    setState(() => _introTools = const []);
  }

  @override
  Widget build(BuildContext context) {
    final tools = _visibleTools;
    final favorites = _visibleFavorites;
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
            bottom: NavPrefs.useEdgeMagneticIsland ||
                !context.tokens.usesFloatingBottomDock,
            child: Column(
          children: [
            const SizedBox(height: 12),
            // 标题居中 + 右上角服务管理入口。
            // 用「等宽左占位 + Expanded(Center) + 图标」三栏，标题才真正居中（对齐「我的」页头部）；
            // Stack + Positioned 方案下 Stack 宽度会被标题文字撑成"文字宽"，图标看起来卡在中间。
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
              child: Row(
                children: [
                  const SizedBox(width: 48), // 与右侧图标等宽
                  Expanded(
                    child: Center(
                      child: Text(
                        '服务',
                        style: TextStyle(
                          fontSize: AppTheme.fontDisplay,
                          fontWeight: FontWeight.bold,
                          color: context.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  _buildManageActionButton(context),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: tools.isEmpty
                  ? _emptyScroll()
                  : _grouped
                      ? _groupedList(tools, favorites)
                      : _flatList(tools),
            ),
          ],
          ),
            ),
          if (_introTools.isNotEmpty)
            Positioned.fill(
              child: ServiceIntroOverlay(
                tools: _introTools,
                onDecided: _onIntroDecided,
                onFinished: _finishIntro,
              ),
            ),
        ],
      ),
      ),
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
    if (t.style == AppDesignStyle.native) {
      return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: LiquidChromeMetalButton(
          onTap: _openServiceSettings,
          tooltip: '服务管理',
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
            child: const Icon(Icons.tune_rounded, size: 19, color: Colors.white),
          ),
        ),
      );
    }
    if (t.style == AppDesignStyle.bisqueDrip) {
      return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: GestureDetector(
          onTap: _openServiceSettings,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: t.surface,
              shape: BoxShape.circle,
              border: Border.all(color: t.cardStrokeColor, width: 0.75),
              boxShadow: t.cardShadows,
            ),
            child: Icon(Icons.tune_rounded, size: 18, color: t.ink),
          ),
        ),
      );
    }
    if (t.style == AppDesignStyle.stubClub) {
      return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: GestureDetector(
          onTap: _openServiceSettings,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: t.cardStrokeColor, width: 1.5),
            ),
            child: Icon(Icons.tune_rounded, size: 18, color: t.ink),
          ),
        ),
      );
    }
    if (t.style == AppDesignStyle.lilacBento) {
      return Padding(
        padding: const EdgeInsets.only(right: 12, bottom: 3),
        child: GestureDetector(
          onTap: _openServiceSettings,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: t.isDark ? t.surface : LilacBentoPalette.lime,
              shape: BoxShape.circle,
              border: Border.all(color: t.cardStrokeColor, width: 2.2),
              boxShadow: [
                BoxShadow(
                  color: t.isDark
                      ? const Color(0xFF07050E)
                      : LilacBentoPalette.ink,
                  offset: const Offset(2.5, 3),
                  blurRadius: 0,
                ),
              ],
            ),
            child: Icon(Icons.tune_rounded,
                size: 18,
                color: t.isDark ? t.ink : LilacBentoPalette.ink),
          ),
        ),
      );
    }
    return IconButton(
      onPressed: _openServiceSettings,
      tooltip: '服务管理',
      iconSize: 22,
      icon: Icon(Icons.tune_rounded, color: context.textSecondary),
    );
  }

  /// 默认形态：单列平铺（历史版本的样子）。
  Widget _flatList(List<ToolModel> tools) {
    final floatingDock = !NavPrefs.useEdgeMagneticIsland &&
        context.tokens.usesFloatingBottomDock;
    final bottomPad = floatingDock ? 108.0 : 24.0;
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottomPad), // v1.7.1 统一页面边距：原 18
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
              onTap: () => _onTap(context, tool),
            ),
          ),
        );
      },
    );
  }

  /// 分组形态：用户自己打开才走这里。四块两列格子。
  Widget _groupedList(List<ToolModel> tools, List<ToolModel> favorites) {
    final groups = _groupOf(tools);
    final floatingDock = !NavPrefs.useEdgeMagneticIsland &&
        context.tokens.usesFloatingBottomDock;
    final bottomPad = floatingDock ? 108.0 : 24.0;
    return ListView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottomPad),
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 14),
          child: BalanceCardsSection(),
        ),
        if (favorites.isNotEmpty) ...[
          _groupHeader('我的收藏', null, favorites.length,
              icon: Icons.star_rounded),
          _grid(favorites),
          const SizedBox(height: 16),
        ],
        for (final g in ServiceGroup.order)
          if ((groups[g] ?? const <ToolModel>[]).isNotEmpty) ...[
            _groupHeader(
              ServiceGroup.titleOf(g),
              ServiceGroup.hintOf(g),
              groups[g]!.length,
              icon: ServiceGroup.iconOf(g),
            ),
            _grid(groups[g]!),
            const SizedBox(height: 16),
          ],
      ],
    );
  }

  Widget _groupHeader(String title, String? hint, int count, {IconData? icon}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 2, right: 2),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: context.textTertiary),
            const SizedBox(width: 5),
          ],
          Text(
            title,
            style: TextStyle(
              fontSize: AppTheme.fontSmall,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
              color: context.textSecondary,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$count',
            style: TextStyle(
              fontSize: AppTheme.fontCaption,
              color: context.textTertiary,
            ),
          ),
          if (hint != null) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTheme.fontCaption,
                  color: context.textTertiary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 两列格子。用 Wrap 而不是 GridView：服务名可能是两行，
  /// childAspectRatio 固定高度会把字裁掉或留出难看的下边距。
  Widget _grid(List<ToolModel> tools) {
    const gap = 10.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = (constraints.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final t in tools)
              SizedBox(
                width: w,
                // 与单列形态一致：刚启用的服务淡入归位（key 里带 pulse 计数，
                // 只有「刚启用」那一下重播，滚动不会重来）。
                child: _TileEnter(
                  key: ValueKey<String>('grid-${t.id}-${_pulse[t.id] ?? 0}'),
                  child: ServiceEntry(
                    tool: t,
                    favorite: _favorites.contains(t.id),
                    highlightTick: _pulse[t.id] ?? 0,
                    onTap: () => _onTap(context, t),
                    onLongPress: () => _toggleFavorite(t.id),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _toggleFavorite(String id) async {
    final next = List<String>.of(_favorites);
    if (next.contains(id)) {
      next.remove(id);
    } else {
      next.add(id);
    }
    setState(() => _favorites = next);
    await StorageService.saveFavoriteServices(next);
  }

  /// 全部服务被隐藏时的空态：给明确出路，不是死胡同。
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
              Icon(Icons.visibility_off_outlined,
                  size: 40, color: context.textTertiary),
              const SizedBox(height: 12),
              Text('所有服务已隐藏',
                  style: TextStyle(
                      fontSize: AppTheme.fontTitle, color: context.textSecondary)),
              const SizedBox(height: 6),
              Text('点右上角设置图标可重新开启',
                  style: TextStyle(
                      fontSize: AppTheme.fontSmall, color: context.textTertiary)),
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: _openServiceSettings,
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: const Text('去设置'),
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
