import '../widgets/lilac_bento_chrome.dart';
import '../widgets/liquid_chrome.dart';
import '../widgets/stub_club_chrome.dart';
import '../widgets/action_panel.dart';
import '../services/inbox_prefs.dart';
import '../services/sources/control_announcement_source.dart';
import '../services/brief_prefs.dart';
import 'message/inbox_settings.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import '../widgets/daily_updates_card.dart';
import '../widgets/empty_state_art.dart';
import '../widgets/state_views.dart';

import '../models/message.dart';
import '../services/app_locale.dart';
import '../services/message_channel_service.dart';
import '../services/current_tab.dart';
import '../services/message_repository.dart';
import '../services/message_source.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import 'message/channel_picker_dialog.dart';
import 'message/message_cards.dart';
import 'message/message_detail.dart';
import 'message/msg_style.dart';
import 'message_settings_page.dart';
import '../widgets/coach_tip.dart';
import '../widgets/style_chrome.dart';

/// 消息页 —— **一个页签 = 一个消息源**，所有源的渲染完全同一套代码。
///
/// 【本页只剩三件事】布局、把手势转成对 [MessageRepository] 的调用、
/// 把仓库状态画出来。加载、入档、预算、失败降级、已读、搜索全在仓库里 ——
/// 所以「新增一个消息来源」在这里是**零改动**（源注册好就自动出现页签）。
///
/// 重构前这里同时维护两套状态（教务处 6 个平铺字段 + 资讯的
/// `Map<channelId, _ChannelState>`）和两套渲染，同一件事写两遍必然漂 ——
/// 「搜索只对教务处生效」「改了同步条数对资讯无效」都是这么来的。
class NotificationPage extends StatefulWidget {
  const NotificationPage({super.key});

  @override
  State<NotificationPage> createState() => _NotificationPageState();
}

class _NotificationPageState extends State<NotificationPage>
    with TickerProviderStateMixin {
  /// 页面**唯一**的状态与操作入口。
  final MessageRepository _repo = MessageRepository();

  /// 全部可订阅栏目（订阅面板用）。
  List<MessageChannel> _allChannels = const [];

  /// 用户当前订阅的栏目 id。
  Set<String> _subscribedIds = {};

  final TextEditingController _searchController = TextEditingController();

  /// 左右滑动切换页签；顺序与 [_tabs] 一致。
  final PageController _tabPageController = PageController();

  /// 搜索框里是否有内容（只用来决定后缀「清除」按钮显不显示）。
  String _searchQuery = '';

  /// 首屏装配中（读订阅集合 + 注册源）。
  bool _booting = true;

  // ---------------- 「累计加载条数」渐隐提示 ----------------
  // 需求原文：「将累计加载的各项条数做成渐变消失提示」。
  // **只在用户主动下拉刷新后**弹一次，停 3 秒后淡出。**不占布局**（浮层），
  // 所以它出现和消失都不会让列表抖一下。
  //
  // 2026-11-23 修 bug：原来每次加载（含进入页面的自动更新）都弹，
  // 用户每次进来都被一条「共 N 条」拦一下，实际信息量为零。
  Timer? _noticeTimer;

  /// 提示内容；`null` = 从来没弹过（首屏前）。
  ({String headline, String? detail})? _noticeData;

  /// 提示是否可见。与 [_noticeData] 分开是**必须的**：
  /// 淡出动画期间内容还得画得出来，若把内容一起置 null，
  /// 就会变成「瞬间消失」而不是「渐变消失」。
  bool _noticeVisible = false;

  /// 已处理到的加载完成序号（见 [MessageRepository.loadSeq]）。
  int _seenLoadSeq = 0;

  /// 本轮加载是否需要弹「共 N 条」。
  ///
  /// 🔴 2026-11-23 修 bug：「每次进入都会弹出现在加载了多少」。
  /// 原来只要 [MessageRepository.loadSeq] 前进就弹，而进入消息页本身就会
  /// 走一次 [MessageRepository.syncAll]（`_boot` + `_onEntered`），于是每次
  /// 进来都弹一条 —— 那不是用户要的信息，是噪音。现在只有**用户自己拉**
  /// （下拉刷新）才弹，自动更新静默完成。
  bool _noticeWanted = false;

  /// 第 9 条 C：首次进消息页，指一下「＋」（订阅更多栏目）。
  bool _showAddTip = false;

  // ---------------- 教程锚点（v2.0.0）----------------
  final GlobalKey _kTabsRow = GlobalKey();
  final GlobalKey _selectedChip = GlobalKey();
  final GlobalKey _kAddChannelBtn = GlobalKey();

  // ---------------- 消息栏目样式（两套，默认纯白） ----------------
  String _messageStyle = StorageService.kMessageStyleCard;

  /// 当前页签（顺序 = 注册顺序 = chip 顺序 = PageView 页序）。
  InboxPrefs? inbox;
  String mode = '全部';
  int? _lastRange;
  Future<void> _pickMode() async {
    final next = await pickAction(
        context,
        '消息筛选',
        [
          panelItem('全部', Icons.inbox_outlined),
          panelItem('未读', Icons.mark_email_unread_outlined),
          panelItem('收藏', Icons.star_outline_rounded),
          panelItem('置顶', Icons.push_pin_outlined),
          panelItem('关注', Icons.bookmark_outline_rounded),
          panelItem('阅读与栏目', Icons.tune_rounded)
        ],
        selected: mode,
        groupAt: 5,
        caption: '长按消息可收藏或置顶');
    if (!mounted || next == null) return;
    if (next == '阅读与栏目' ||
        next == '关注' && inbox?.list('follow').isEmpty == true) {
      await Navigator.push(
          context, MaterialPageRoute(builder: (_) => const InboxSettings()));
      if (!mounted ||
          next == '阅读与栏目' ||
          inbox?.list('follow').isEmpty == true) {
        return;
      }
    }
    setState(() => mode = next);
    if (next != '全部') {
      final i = _tabs.indexWhere((t) => t.id == kDailyChannelId);
      if (i >= 0) {
        _switchTo(i);
        if (_tabPageController.hasClients) _tabPageController.jumpToPage(i);
      }
    }
  }

  Future<void> _quick(Message m) async {
    final prefs = inbox;
    if (prefs == null || !prefs.current) return;
    final fav = prefs.saved('fav').contains(m),
        pin = prefs.saved('pin').contains(m);
    final choice = await pickAction(context, m.title, [
      panelItem(fav ? '取消收藏' : '收藏',
          fav ? Icons.star_rounded : Icons.star_outline_rounded,
          id: 'fav'),
      panelItem(pin ? '取消置顶' : '置顶', Icons.push_pin_outlined, id: 'pin'),
      if (_repo.isUnread(m)) panelItem('标为已读', Icons.done_rounded, id: 'read')
    ]);
    if (!mounted || choice == null || !prefs.current) return;
    if (choice == 'read') {
      await _repo.markRead(m);
      return;
    }
    await prefs.toggle(choice, m);
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text(choice == 'fav'
                ? (fav ? '已取消收藏' : '已收藏，可在消息筛选中查看')
                : (pin ? '已取消置顶' : '已置顶'))));
    }
  }

  Timer? boundary;
  List<MessageChannel> get _tabs {
    final list = _repo.registeredSources.map((s) => s.channel).toList();
    final order = inbox?.list('order') ?? [];
    return [
      for (final id in MessageChannelService.orderedIds(list.map((c) => c.id), order))
        ...list.where((c) => c.id == id)
    ];
  }

  Future<void> updateInbox() async {
    final v = await InboxPrefs.load();
    if (!mounted || !v.current) return;
    final range = v.number('range', 2);
    final refreshRange = _lastRange != null && _lastRange != range;
    _lastRange = range;
    setState(() => inbox = v);
    final now = DateTime.now();
    final time = v.brief.boundary(now);
    boundary?.cancel();
    if (time != null) boundary = Timer(time.difference(now), updateInbox);
    if (!_booting) {
      if (refreshRange) {
        await _repo.load(kDailyChannelId,
            mode: FetchMode.archive, silent: true);
      }
      if (mounted && _tabPageController.hasClients) {
        _tabPageController.jumpToPage(_currentTabIndex);
      }
    }
  }

  Future<void> _manualRefresh() async {
    _noticeWanted = true;
    try {
      await _repo.syncAll();
    } finally {
      _noticeWanted = false;
    }
  }

  /// 当前选中的页签下标；找不到时回落 0。
  int get _currentTabIndex {
    final tabs = _tabs;
    final id = _repo.activeChannelId;
    if (id == null) return 0;
    final i = tabs.indexWhere((t) => t.id == id);
    return i < 0 ? 0 : i;
  }

  @override
  void initState() {
    super.initState();
    for (final v in [
      InboxPrefs.revision,
      BriefPrefs.revision,
      StorageService.accountRevision
    ]) {
      v.addListener(updateInbox);
    }
    updateInbox();
    // 第 9 条 C：只在真正进到消息页且没看过时弹。
    unawaited(StorageService.loadGuideSeen('message_add').then((seen) {
      if (!mounted || seen) return;
      setState(() => _showAddTip = true);
    }));
    _loadMessageStyle();
    // 发布-订阅是**两端**契约：只写 notifyListeners() 而没人订阅，
    // 等于没接线（历史上「搜索完全失效」就是这么来的）。
    _repo.addListener(_onRepoChanged);
    // 用户真正切到消息页时才更新（App 启动会预热所有 Tab，预热不联网）。
    _unsubEntered = CurrentTab.addListener(_onEntered);
    // 从「我的 → 设置 → 消息设置」改开关时没有本页的 repository，
    // 只能靠信号把「内存镜像过期了」传回来（见 MessageSettingsSignals）。
    MessageSettingsSignals.autoRefreshChanged.addListener(_onAutoRefreshSignal);
    MessageSettingsSignals.styleChanged.addListener(_loadMessageStyle);
    MessageSettingsSignals.syncCountChanged.addListener(_onSyncCountChanged);
    _boot();
  }

  /// 另一个入口改了「每次进入自动更新」→ 把开关重读进内存镜像。
  ///
  /// `initSettings()` 只读存储并 `_notify()`，幂等；本页已 dispose 时它也安全
  /// （内部判 `_disposed`），这里再判一次 mounted 是防 setState 落到死树上。
  void _onAutoRefreshSignal() {
    if (!mounted) return;
    unawaited(_repo.initSettings());
  }

  void _onRepoChanged() {
    if (!mounted) return;
    final seq = _repo.loadSeq;
    if (seq != _seenLoadSeq) {
      _seenLoadSeq = seq;
      // 序号照样推进（否则下一次用户主动刷新会被误判成「同一轮」），
      // 但只有主动刷新那一次才弹提示。
      if (_noticeWanted) {
        _noticeWanted = false;
        _armCountNotice();
      }
    }
    setState(() {});
  }

  /// 每次加载结束（[MessageRepository.loadSeq] 前进）都重排一次提示。
  ///
  /// 🔴 **不能**用 `isLoading` 的 true→false 边沿来触发：强刷全部源是**串行**的，
  /// 五个源中间会回落 4 次，边沿会采到 4 次「假结束」→ 提示闪 5 下。
  /// 序号是单调的，一次加载一次递增，天然不会有这个问题。
  void _armCountNotice() {
    final data = _countNoticeData();
    if (data == null) return;
    _noticeTimer?.cancel();
    _noticeData = data;
    _noticeVisible = true;
    _noticeTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      setState(() => _noticeVisible = false);
    });
  }

  /// 「共 N 条 / 各栏目 N 条」。
  ///
  /// 只统计**已加载**的（[MessageRepository.loadedCounts]），也就是用户此刻
  /// 真的能在列表里看到的数量 —— 报「档案里有多少」会与「已加载 N 条」打架。
  ({String headline, String? detail})? _countNoticeData() {
    final counts = _repo.loadedCounts;
    final total = _repo.loadedTotal;
    if (counts.isEmpty || total == 0) return null;
    final parts = counts
        .where((e) => e.count > 0)
        .map((e) => '${e.name} ${e.count}')
        .toList(growable: false);
    if (parts.isEmpty) return null;
    return (
      headline: S.trArgs('共 {n} 条', {'n': total}),
      detail: parts.join(' · '),
    );
  }

  /// 首屏：读设置 → 读已读状态 → 读订阅集合 → 注册源 → **一次性更新全部源**。
  ///
  /// 🔴 [MessageRepository.initSettings] 必须在加载**之前**跑完：
  /// 「每次进入自动更新」决定要不要联网，设置还没读进来时它会拿着默认值
  /// 做决定（关掉开关的用户照样被联网）。
  ///
  /// 🔴 这里用 `loadIfNeeded: false` + [MessageRepository.syncAll]：
  /// 选中第一个页签只是**定页签**，加载由批量更新统一负责 ——
  /// 两边都加载的话第一个源会被白跑两趟。
  Future<void> _boot() async {
    await _repo.initSettings();
    await _repo.initReadState();
    final subscribed = await MessageChannelService.loadSubscribed();
    await _repo.registerSources(subscribedIds: subscribed);
    if (!mounted) return;
    setState(() {
      _allChannels = MessageChannelService.allChannels;
      _subscribedIds = subscribed;
      _booting = false;
    });
    final tabs = _tabs;
    if (tabs.isEmpty) return;
    // 只定页签，不单独加载 —— 下面的批量更新会把**所有**页签都铺好。
    _repo.setActive(tabs.first.id, loadIfNeeded: false);
    // 预热时**照常加载**：各页预热间隔 400ms，请求天然错开，
    // 不会同时打出去；而切页时内容已经就绪 → 没有「空 → 满」的闪动。
    unawaited(_refreshWhenEntered(initial: true));
  }

  /// 注销「用户进入」监听。
  void Function()? _unsubEntered;

  bool _refreshingOnEntry = false;
  FetchMode? _pendingCountRefresh;

  void _onSyncCountChanged() {
    final change = MessageSettingsSignals.syncCountChanged.value;
    if (change == null) return;
    _pendingCountRefresh =
        change.after > change.before ? FetchMode.full : FetchMode.archive;
  }

  void _onEntered(NavPageRef page) {
    if (page != NavPageRef.message || !mounted || _booting) return;
    unawaited(_refreshWhenEntered());
  }

  Future<void> _refreshWhenEntered({bool initial = false}) async {
    if (_refreshingOnEntry) return;
    _refreshingOnEntry = true;
    try {
      final pending = _pendingCountRefresh;
      _pendingCountRefresh = null;
      if (pending == FetchMode.full) {
        await _repo.refreshAll(mode: FetchMode.full);
      } else if (pending == FetchMode.archive) {
        await _repo.primeArchives();
      } else if (initial || _repo.autoRefresh) {
        await _refreshFromEntry();
      }
    } finally {
      _refreshingOnEntry = false;
      if (mounted &&
          _pendingCountRefresh != null &&
          CurrentTab.current == NavPageRef.message) {
        unawaited(_refreshWhenEntered());
      }
    }
  }

  /// 进页面时的更新。
  ///
  /// - 「每次进入自动更新」开（默认）→ [MessageRepository.syncAll]：
  ///   铺档案 + 串行联网更新全部源，界面出一条总的更新条。
  /// - 关 → 只读档案（[FetchMode.archive]），**档案为空才兜底抓一次**
  ///   （否则全新安装的用户面对一个空页面，且怎么点都没有内容）。
  ///
  /// 🔴 两条路都必须 `silent: true`（用户 2026-11-24 报的实机问题：
  /// 「开启自动刷新时，会触发不加载缓存的重新刷新，影响视觉体验」）。
  ///
  /// 进页面这一趟属于「后台补一次网」：本机档案先原样显示，数字悄悄变新。
  /// 之前传的是非静默，于是每进一次页面就亮更新条、每个源都置 loading，
  /// 列表先被清成骨架再填回来 —— 用户看到的就是「白闪一下 + 重排」。
  /// 用户主动下拉刷新走 [_buildChannelBody] 的 RefreshIndicator，
  /// 那里才是非静默（要看到进度、要拿到「共 N 条」的提示）。
  /// [silent] 默认 true（后台补一次网，不动界面）。
  ///
  /// **只有「用户刚改完订阅」那一处传 false**：那时被新勾上的栏目从没加载过，
  /// 静默跑会让它先显示「这个栏目还没有消息」，等网络回来才变出内容 ——
  /// 用户刚点的动作却先得到一句「没有消息」，比转圈更让人困惑。
  Future<void> _refreshFromEntry({bool silent = true}) => _repo.autoRefresh
      ? _repo.syncAll(silent: silent)
      : _repo.refreshAll(mode: FetchMode.archive, silent: silent);

  @override
  void dispose() {
    boundary?.cancel();
    for (final v in [
      InboxPrefs.revision,
      BriefPrefs.revision,
      StorageService.accountRevision
    ]) {
      v.removeListener(updateInbox);
    }
    MessageSettingsSignals.autoRefreshChanged
        .removeListener(_onAutoRefreshSignal);
    MessageSettingsSignals.styleChanged.removeListener(_loadMessageStyle);
    MessageSettingsSignals.syncCountChanged.removeListener(_onSyncCountChanged);
    _unsubEntered?.call();
    _noticeTimer?.cancel();
    _repo.removeListener(_onRepoChanged);
    _searchController.dispose();
    _tabPageController.dispose();
    _repo.dispose();
    super.dispose();
  }

  // ---------------- 样式 ----------------

  Future<void> _loadMessageStyle() async {
    final s = await StorageService.loadMessageStyle();
    if (!mounted) return;
    MsgStyle.card = s == StorageService.kMessageStyleCard;
    if (s == _messageStyle) return;
    setState(() => _messageStyle = s);
  }

  /// 右上角齿轮 → **独立设置页**；返回时无条件重读样式，立即生效。
  Future<void> _openSettings() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => MessageSettingsPage(repository: _repo),
    ));
    await _loadMessageStyle();
    if (!mounted) return;
    setState(() {});
  }

  // ---------------- 订阅 ----------------

  /// 打开订阅面板；用户点「完成」才落盘并重注册源。
  Future<void> _showChannelPicker() async {
    if (_allChannels.isEmpty) {
      _allChannels = MessageChannelService.allChannels;
    }
    final picked = await showChannelPickerDialog(
      context,
      channels: _allChannels,
      selected: _subscribedIds,
    );
    if (picked == null || !mounted) return;

    await MessageChannelService.saveSubscribed(picked);
    // 重新注册：被取消的源整体撤下，新勾上的源立刻可用。
    await _repo.registerSources(subscribedIds: picked);
    if (!mounted) return;
    setState(() => _subscribedIds = picked);
    _syncActiveTab();
    // 新勾上的栏目还是空的（从没加载过）—— 顺手走一次总的更新。
    // 这里**必须非静默**：用户刚勾完就想看到东西，转圈是正确反馈；
    // 静默会让新页签先冒出一句「还没有消息」。取消订阅不会走到这里造成
    // 多余请求：注册表里已经没有那个源了。
    unawaited(_refreshFromEntry(silent: false));
  }

  Future<void> _dismissAddTip() async {
    await StorageService.saveGuideSeen('message_add');
    if (!mounted) return;
    setState(() => _showAddTip = false);
  }

  /// 让「当前页签」始终有效：被取消订阅后落到第一个栏目。
  void _syncActiveTab() {
    final tabs = _tabs;
    if (tabs.isEmpty) {
      _repo.setActive('');
      return;
    }
    final active = _repo.activeChannelId;
    if (active != null && tabs.any((t) => t.id == active)) return;
    _repo.setActive(tabs.first.id);
    if (_tabPageController.hasClients) _tabPageController.jumpToPage(0);
  }

  // ---------------- 页签切换 ----------------

  void _switchTo(int i, {bool animate = false}) {
    final tabs = _tabs;
    if (i < 0 || i >= tabs.length) return;
    _repo.setActive(tabs[i].id);
    if (context.tokens.isAiry) {
      // 横滑消息列表时，让已选栏目也进入可视范围，不移动外层主导航。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final chip = _selectedChip.currentContext;
        if (chip == null || !mounted) return;
        final target = chip.findRenderObject();
        if (target == null || !target.attached) return;
        Scrollable.of(chip).position.ensureVisible(
              target,
              alignment: .5,
              duration: MediaQuery.disableAnimationsOf(chip)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOut,
            );
      });
    }
    if (animate && _tabPageController.hasClients) {
      _tabPageController.animateToPage(i,
          duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
    }
  }

  // ---------------- 搜索 ----------------

  void _onSearchChanged(String value) {
    setState(() => _searchQuery = value);
    // 防抖与「只重载当前页签」都在仓库里（搜索是仓库级能力，与具体源无关）。
    if (value.trim().isEmpty) {
      _repo.clearQuery();
    } else {
      _repo.onQueryChanged(value);
    }
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _searchQuery = '');
    _repo.clearQuery();
  }

  /// 是否有任何栏目还有未读（决定「全部已读」按钮是否可用）。
  bool get _hasUnread {
    for (final t in _tabs) {
      final state = _repo.stateOf(t.id);
      if (state.items.any((m) => _repo.isUnread(m))) return true;
    }
    return false;
  }

  Future<void> _markAllRead() async {
    await _repo.markAllRead();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.tr('已把当前消息标为已读'))),
    );
  }

  // ---------------- 详情 ----------------

  Future<void> _openDetail(MessageChannel ch, Message m) async {
    // 先标已读再进详情：仓库会通知，列表红点立刻消失
    // （历史上这里只写存储、不更新内存，返回后红点还在）。
    await _repo.markRead(m);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => MessageDetailPage(
        message: m,
        sourceName: _tabs.where((c) => c.id == m.sourceId).firstOrNull?.name ??
            m.badge ??
            ch.name,
        loader: _repo.loadDetail,
      ),
    ));
  }

  // ---------------- 视图 ----------------

  Widget _buildHeader() {
    final tokens = context.tokens;
    Widget airyAction(String tip, IconData icon, VoidCallback? action,
            {bool selected = false}) =>
        IconButton(
          tooltip: tip,
          onPressed: action,
          icon: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: selected ? tokens.accentWash : tokens.surface,
              shape: BoxShape.circle,
            ),
            child: Icon(icon,
                size: 19,
                color: selected
                    ? tokens.actionInk
                    : action == null
                        ? tokens.inkTertiary.withValues(alpha: .45)
                        : tokens.inkSecondary),
          ),
        );
    Widget chrome(String label, IconData icon, VoidCallback? action,
            {bool solid = false}) =>
        Padding(
          padding: const EdgeInsets.all(4),
          child: LiquidChromeMetalButton(
            tooltip: label,
            onTap: action,
            tone: solid
                ? LiquidChromeMetalTone.solid
                : LiquidChromeMetalTone.silver,
            borderRadius: 999,
            width: 40,
            height: 40,
            padding: EdgeInsets.zero,
            child: Icon(icon,
                size: 20,
                color: solid
                    ? LiquidChromePalette.rimBright
                    : (action == null
                        ? context.textTertiary.withValues(alpha: .4)
                        : context.tokens.ink)),
          ),
        );

    return Padding(
      padding: tokens.isAiry
          ? const EdgeInsets.fromLTRB(16, 6, 8, 6)
          : const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      mode == '全部' ? S.tr('消息通知') : mode,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppTheme.fontDisplay,
                        fontWeight:
                            tokens.isAiry ? FontWeight.w800 : FontWeight.bold,
                        letterSpacing: -0.5,
                      ),
                    )),
                const SizedBox(height: 4),
                if (mode != '全部')
                  InkWell(
                      onTap: () => setState(() => mode = '全部'),
                      child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text('清除筛选  ×',
                              style: TextStyle(
                                  fontSize: AppTheme.fontSmall,
                                  color: context.actionColor))))
                else
                  Text(
                    _booting
                        ? S.tr('加载中…')
                        // 「每日消息」是汇总视图、不是可订阅栏目，不计入栏目数。
                        : S.trArgs('共 {n} 个栏目', {
                            'n': _tabs
                                .where((t) => t.id != kDailyChannelId)
                                .length
                          }),
                    style: TextStyle(
                      fontSize: AppTheme.fontSmall,
                      color: tokens.isAiry
                          ? tokens.inkSecondary
                          : context.textTertiary,
                    ),
                  ),
              ],
            ),
          ),
          if (tokens.isAiry) ...[
            airyAction(
                '消息筛选',
                mode == '全部'
                    ? Icons.filter_list_rounded
                    : Icons.filter_alt_rounded,
                _pickMode,
                selected: mode != '全部'),
            airyAction(S.tr('全部标为已读'), Icons.done_all_rounded,
                _hasUnread ? _markAllRead : null),
            airyAction(S.tr('消息设置'), Icons.settings_outlined, _openSettings),
          ] else if (context.tokens.isNativeChrome) ...[
            chrome(
                '消息筛选',
                mode == '全部'
                    ? Icons.filter_list_rounded
                    : Icons.filter_alt_rounded,
                _pickMode,
                solid: mode != '全部'),
            chrome(S.tr('全部标为已读'), Icons.done_all_rounded,
                _hasUnread ? _markAllRead : null),
            chrome(S.tr('消息设置'), Icons.settings_outlined, _openSettings),
          ] else ...[
            IconButton(
                padding: const EdgeInsets.all(4),
                tooltip: '消息筛选',
                onPressed: _pickMode,
                icon: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                        border: Border.all(color: context.borderColor),
                        color: mode == '全部'
                            ? context.cardColor
                            : context.actionColor),
                    child: Icon(
                        mode == '全部'
                            ? Icons.filter_list_rounded
                            : Icons.filter_alt_rounded,
                        size: 20,
                        color: mode == '全部'
                            ? context.textSecondary
                            : AppTheme.foregroundOn(context.actionColor)))),
            // 「全部已读」：没有未读时置灰。热区 48，视觉仍是 40。
            Tooltip(
              message: S.tr('全部标为已读'),
              child: GestureDetector(
                onTap: _hasUnread ? _markAllRead : null,
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Center(
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardColor,
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Icon(
                        Icons.done_all_rounded,
                        size: 20,
                        color: _hasUnread
                            ? context.textSecondary
                            : context.textTertiary.withValues(alpha: 0.4),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Tooltip(
              message: S.tr('消息设置'),
              child: GestureDetector(
                onTap: _openSettings,
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Center(
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardColor,
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Icon(
                        Icons.settings_outlined,
                        size: 20,
                        color: context.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterChips() {
    final tabs = _tabs;
    if (context.tokens.isAiry) {
      final current = _currentTabIndex;
      // 栏目数量有限。全部排在一行，横滑到最末页时也能立刻找到对应的标签。
      return SingleChildScrollView(
        key: _kTabsRow,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          for (var i = 0; i < tabs.length; i++)
            Padding(
              key: current == i ? _selectedChip : null,
              padding: const EdgeInsets.only(right: 8),
              child: _chipShell(
                selected: current == i,
                onTap: () {
                  if (current != i) _switchTo(i, animate: true);
                },
                label: tabs[i].name,
              ),
            ),
          _buildAddChannelButton(),
        ]),
      );
    }
    return SizedBox(
      key: _kTabsRow,
      height: 44,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        scrollDirection: Axis.horizontal,
        // 末位固定是「＋」：已订阅栏目插在它之前，故加号始终在最右。
        itemCount: tabs.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          if (index >= tabs.length) return _buildAddChannelButton();
          final t = tabs[index];
          final selected = index == _currentTabIndex;
          final chip = _chipShell(
            selected: selected,
            // 点 chip 时也让 PageView 滑过去，两者永远同步
            onTap: () {
              if (selected) return;
              _switchTo(index, animate: true);
            },
            label: t.name,
           );
           if (t.id != kControlAnnouncementChannelId && t.id != kDailyChannelId) return chip;
           return _ChannelGlint(key: ValueKey(t.id), child: chip);
        },
      ),
    );
  }

  /// 统一的 chip 外壳（所有栏目共用，保证视觉一致）。
  Widget _chipShell({
    required bool selected,
    required VoidCallback onTap,
    required String label,
  }) {
    final t = context.tokens;
    final isStomp = t.style == AppDesignStyle.stompboxGig;
    final evenChipColor =
        t.accentPalette[label.hashCode.abs() % t.accentPalette.length];
    final selBg = switch (t.style) {
      AppDesignStyle.stompboxGig =>
        t.isDark ? DesignTokens.stompboxYellow : DesignTokens.stompboxInk,
      AppDesignStyle.evenKeel => evenChipColor,
      AppDesignStyle.native => t.ctaFill,
      AppDesignStyle.bisqueDrip => t.ctaFill,
      AppDesignStyle.stubClub => StubClubPalette.mustard,
      AppDesignStyle.lilacBento => LilacBentoPalette.lime,
      AppDesignStyle.classic => AppTheme.primaryColor,
    };
    final selFg = switch (t.style) {
      AppDesignStyle.stompboxGig =>
        t.isDark ? DesignTokens.stompboxInk : DesignTokens.stompboxYellow,
      AppDesignStyle.native => t.ctaForeground,
      AppDesignStyle.bisqueDrip => t.ctaForeground,
      AppDesignStyle.stubClub => StubClubPalette.ink,
      AppDesignStyle.lilacBento => LilacBentoPalette.ink,
      AppDesignStyle.evenKeel => evenChipColor == const Color(0xFFFFBE1A)
          ? const Color(0xFF171033)
          : Colors.white,
      AppDesignStyle.classic => AppTheme.onPrimaryColor,
    };
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      child: FilterChip(
        selected: selected,
        showCheckmark: false,
        backgroundColor: t.isAiry ? t.surface : context.cardColor,
        selectedColor: selBg,
        side: t.isAiry || t.style == AppDesignStyle.evenKeel
            ? BorderSide.none
            : BorderSide(
                color: isStomp ? t.cardStrokeColor : context.borderColor,
                width: isStomp ? 2 : 1,
              ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            isStomp
                ? 0
                : (t.style.isClassic ? AppTheme.radiusLg : t.radiusPill),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        label: Text(
          label,
          style: TextStyle(
            fontSize: AppTheme.fontSmall,
            fontWeight: selected
                ? (isStomp ? FontWeight.w900 : FontWeight.w600)
                : FontWeight.w500,
            color: selected ? selFg : context.textPrimary,
          ),
        ),
        onSelected: (_) => onTap(),
      ),
    );
  }

  /// 「＋」：打开订阅面板。
  Widget _buildAddChannelButton() {
    return Center(
      key: _kAddChannelBtn,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: _showChannelPicker,
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              shape: BoxShape.circle,
              border: Border.all(color: context.borderColor),
            ),
            child:
                Icon(Icons.add_rounded, size: 19, color: context.textSecondary),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBox() {
    final t = context.tokens;
    final field = TextField(
      controller: _searchController,
      onChanged: _onSearchChanged,
      style: TextStyle(fontSize: AppTheme.fontBody, color: context.textPrimary),
      decoration: InputDecoration(
        isDense: true,
        hintText: S.tr('搜索标题'),
        hintStyle:
            TextStyle(fontSize: AppTheme.fontBody, color: context.textTertiary),
        prefixIcon:
            Icon(Icons.search_rounded, size: 20, color: context.textTertiary),
        suffixIcon: _searchQuery.isNotEmpty
            ? IconButton(
                tooltip: S.tr('清除搜索'),
                icon: Icon(Icons.close_rounded,
                    size: 18, color: context.textTertiary),
                onPressed: _clearSearch,
              )
            : null,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
      ),
    );
    return Padding(
      padding: t.isAiry
          ? const EdgeInsets.fromLTRB(16, 6, 16, 0)
          : const EdgeInsets.fromLTRB(20, 10, 20, 0),
      child: context.tokens.isNativeChrome
          ? LiquidChromeSurface(
              borderRadius: AppTheme.radiusMd,
              child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: field))
          : Container(
              constraints: const BoxConstraints(minHeight: 44),
              decoration: BoxDecoration(
                color: t.isAiry ? t.surface : context.cardColor,
                borderRadius: BorderRadius.circular(
                    t.isAiry ? t.radiusLg : AppTheme.radiusMd),
                border:
                    t.isAiry ? null : Border.all(color: context.borderColor),
              ),
              child: field,
            ),
    );
  }

  /// 每日提醒、天气和公告共用列表，窄屏和放大字体时也能一次滑到底。
  Widget _buildChannelContent(MessageChannel ch) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final raw = _repo.stateOf(ch.id);
    final prefs = inbox?.current == true ? inbox : null;
    final across = ch.id == kDailyChannelId && mode != '全部';
    final data = across
        ? [
            ...raw.items,
            for (final c in _tabs)
              if (c.id != ch.id)
                for (final m in _repo.stateOf(c.id).items)
                  m.copyWith(badge: c.name)
          ]
        : raw.items;
    final pins = prefs?.saved('pin').toSet() ?? <Message>{};
    final stars = prefs?.saved('fav').toSet() ?? <Message>{};
    final state = raw.copyWith(
        error: raw.error,
        items: prefs?.filter(data, mode, _repo.isUnread,
                channel: ch.id, search: _searchQuery) ??
            raw.items);
    final daily =
        mode == '全部' && ch.id == kDailyChannelId && _searchQuery.trim().isEmpty;
    final header = Padding(
       padding: EdgeInsets.symmetric(horizontal: MsgStyle.card ? 0 : 14),
       child: const Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
         DailyUpdatesCard(),
       ]),
     );

    if (daily && state.items.isEmpty) {
      return RefreshIndicator(
        color: context.actionColor,
        onRefresh: _manualRefresh,
        child: ListView(
          padding: MsgStyle.card ? const EdgeInsets.symmetric(horizontal: 14) : EdgeInsets.zero,
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            header,
            if (state.loading)
              const SizedBox(height: 150, child: LoadingState())
            else if (state.error != null)
              _channelError(ch, state.error!, isDark)
            else
              const AppEmptyState(
                variant: EmptyArtVariant.inbox,
                title: '暂无新的订阅消息，下拉可刷新',
              ),
          ],
        ),
      );
    }
    if (state.loading && state.items.isEmpty) {
      return const LoadingState();
    }
    if (state.error != null && state.items.isEmpty) {
      return _channelError(ch, state.error!, isDark);
    }
    if (state.items.isEmpty) {
      // 空态也要能下拉。原来这里直接返回空态组件、外面没套 RefreshIndicator，
      // 而空态文案写着「下拉可刷新」—— 用户拉半天毫无反应（审查 A5 P1-1）。
      return RefreshIndicator(
        color: context.actionColor,
        onRefresh: _manualRefresh,
        child: LayoutBuilder(
          builder: (ctx, cons) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              SizedBox(
                height: cons.maxHeight,
                child: _channelEmpty(ch, isDark,
                    searching: _searchQuery.trim().isNotEmpty),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: context.actionColor,
      // 下拉刷新 = **更新全部**（不是只更新当前这一个页签）。
      // 理由：更新条只有一条、进度是「N 个源里的第几个」，单刷一个源时
      // 那条进度只会显示 1/1 —— 与「总的更新」这个概念自相矛盾。
      // 另外它**不受「每次进入自动更新」影响** —— 那是用户的明确动作。
      onRefresh: _manualRefresh,
      // 🔴 移动端默认**没有**滚动条（MaterialScrollBehavior 只给桌面平台加），
      //    长列表滑到哪儿全靠记忆 —— 这就是「滑动质感缺失」的一大块。
      //    这里显式加一根细滚动条，滑动时右侧淡入、停手后淡出。
      //
      // ⚠️ `notificationPredicate` 必须自定义：消息列表套在 **PageView** 里，
      //    Scrollbar 的默认谓词是 `depth == 0`，会把嵌套层（depth>0）的
      //    通知全部过滤掉 → 滚动条永远不显示。
      child: Scrollbar(
        thumbVisibility: false,
        thickness: 3,
        radius: const Radius.circular(3),
        notificationPredicate: (n) => n.depth == 1,
        child: ListView.separated(
          // 内容不足一屏时也要能下拉刷新
          physics: const AlwaysScrollableScrollPhysics(),
          // 无缝白底：左右不留页面边距（行内自带 20），分割线贯通到屏幕两侧
          padding: MsgStyle.card
              ? (context.tokens.isAiry
                  ? const EdgeInsets.fromLTRB(16, 8, 16, 24)
                  : const EdgeInsets.fromLTRB(14, 10, 14, 24))
              : const EdgeInsets.fromLTRB(0, 4, 0, 24),
          itemCount: state.items.length + (daily ? 2 : 1),
          separatorBuilder: (_, i) => (daily
                  ? i > 0 && i < state.items.length
                  : i < state.items.length - 1)
              ? (MsgStyle.card
                  ? const SizedBox.shrink()
                  : Divider(height: 1, color: context.borderColor))
              : const SizedBox.shrink(),
          itemBuilder: (ctx, index) {
            if (daily && index == 0) return header;
            final i = daily ? index - 1 : index;
            // 末尾一行：已加载条数（不再有「加载更多」，也就没有分页状态）
            if (i == state.items.length) {
              return _loadedCountLabel(state.items.length);
            }
            final m = state.items[i];
            return MessageCard(
              // 🔴 列表项必须有**稳定 key**：没有 key 时数据更新会按位置
              //    复用子节点 → 已读红点、标题在滑动中错位串行。
              key: ValueKey(m.key),
              pinned: pins.contains(m), starred: stars.contains(m),
              followed: prefs?.matches(m, 'follow') ?? false,
              onLongPress: () => _quick(m),
              message: m,
              isUnread: _repo.isUnread(m) &&
                  (inbox?.alerts(m) ?? true) &&
                  inbox?.has('mute', ch.id) != true,
              // 来源小标识：只有「每日消息」这种**跨来源混合列表**才需要，
              // 单一栏目的列表里来源是显然的（页签写着），再标一次是噪音。
              showBadge: ch.id == kDailyChannelId,
              onTap: () => _openDetail(ch, m),
            );
          },
        ),
      ),
    );
  }

  /// 「已加载 N 条」——取代原先的「加载更多… / 已显示全部公告」。
  ///
  /// 列表是懒渲染的（一次只画十来行），200 条和 400 条的渲染成本几乎一样，
  /// 所以不做上滑分页；用户只需要知道「现在手里有多少条」以及
  /// 「要更多就去设置里调大」。
  Widget _loadedCountLabel(int n) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: Text(
            S.trArgs('已加载 {n} 条', {'n': n}),
            style: TextStyle(
                fontSize: AppTheme.fontSmall, color: context.textTertiary),
          ),
        ),
      );

  Widget _channelEmpty(MessageChannel ch, bool isDark,
          {bool searching = false}) =>
      EmptyState(
        icon: searching ? Icons.search_off_rounded : Icons.inbox_outlined,
        // 搜索无结果 → 放大镜；栏目无内容 → 信封（消息本身的属性）。
        artVariant: searching ? EmptyArtVariant.search : EmptyArtVariant.inbox,
        message: searching
            ? S.tr('未找到相关标题')
            : mode == '全部'
                ? S.trArgs('暂无{name}内容', {'name': ch.name})
                : '暂无$mode消息',
        hint: searching
            ? S.tr('换个关键词试试')
            : switch (mode) {
                '收藏' || '置顶' => '长按消息即可$mode，切到每日消息查看全部',
                '关注' => '在「阅读与栏目」设置想关注的关键词',
                '未读' => '已读完，切回全部查看历史消息',
                _ => S.tr('下拉可刷新'),
              },
      );

  Widget _channelError(MessageChannel ch, String msg, bool isDark) =>
      ErrorState(
        message: msg,
        retryLabel: S.tr('重新加载'),
        onRetry: () => _repo.load(ch.id, mode: FetchMode.incremental),
      );

  /// 一个栏目都没订阅时的空态 —— 必须显式给出，否则页面只剩一排「＋」。
  Widget _noChannels(bool isDark) => EmptyState(
        icon: Icons.inbox_outlined,
        // 未订阅任何栏目 → 一张「待添加的订阅卡片」。
        artVariant: EmptyArtVariant.subscribe,
        message: S.tr('还没有订阅任何栏目'),
        hint: S.tr('点右上角「＋」挑选想看的栏目'),
        action: ElevatedButton.icon(
          onPressed: _showChannelPicker,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text(S.tr('订阅栏目')),
        ),
      );

  // ---------------- 总的更新条 / 轻量提示 ----------------

  /// **一条**总的更新条，浮在列表底部（**不占布局**，出现消失都不抖）。
  ///
  /// 为什么不放在顶部：它要带文字（`正在更新 3/5 · 12s`）。顶部的文字条会
  /// 把下面的列表整体推下去，每次更新都蹿一格；底部浮层则完全不动布局，
  /// 而且能和「更新完成」的提示**共用同一个位置**，视觉上是同一条东西
  /// 从「进行中」变成「已完成」，而不是两个东西一进一出。
  ///
  /// 两个状态共用外层容器，靠 [AnimatedOpacity] / [AnimatedSlide] 过渡。
  Widget _buildStatusBar() {
    final busy = _repo.isBusy;
    final data = _noticeData;
    final showNotice = !busy && _noticeVisible && data != null;

    return AnimatedOpacity(
      opacity: (busy || showNotice) ? 1 : 0,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOut,
      child: AnimatedSlide(
        offset: (busy || showNotice) ? Offset.zero : const Offset(0, 0.4),
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOut,
        child: busy
            ? Center(child: _syncPill())
            : (data == null
                ? const SizedBox.shrink()
                : Center(child: _noticePill(data))),
      ),
    );
  }

  /// 状态一：**更新中**。左侧小进度环 + 文案 + 计时，底下一条细进度。
  ///
  /// 宽度**固定**：`正在更新 3/5` 的位数会变（1/5 → 10/5 之类），
  /// 让它自适应宽度的话下面那条细进度会跟着一会儿长一会儿短，很跳。
  Widget _syncPill() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = _repo.refreshProgress;
    // 没有批量进度（单源加载）→ 不确定进度。total<=0 按跑完画，免得除零。
    final double? value = p == null
        ? null
        : (p.total <= 0 ? 1.0 : (p.done / p.total).clamp(0, 1));
    final label = p == null
        ? S.tr('更新中')
        : S.trArgs('更新中 {done}/{total}', {'done': p.done, 'total': p.total});

    return Container(
      width: 214,
      padding: const EdgeInsets.fromLTRB(11, 8, 11, 8),
      decoration: BoxDecoration(
        // 轻量化：底色更透、描边更淡、阴影几乎不要 —— 状态条不该抢内容。
        color: context.tokens.isAiry
            ? context.tokens.surface
            : isDark
                ? const Color(0xD91E1E1E)
                : const Color(0xD9FFFFFF),
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(
            color: isDark
                ? context.borderColor
                : context.borderColor.withValues(alpha: 0.7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.035),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _progressRing(value),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    fontWeight: FontWeight.w500,
                    color: context.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                _formatElapsed(_repo.busyElapsed),
                style: TextStyle(
                  fontSize: AppTheme.fontCaption,
                  // 等宽数字：秒数从 9s → 10s 时宽度不变，不会把左边的
                  // 文案挤得抖一下。
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: context.textTertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          // 内嵌细进度条：**确定性**时按 done/total 填充，否则来回扫。
          ClipRRect(
            borderRadius: BorderRadius.circular(1),
            child: SizedBox(
              height: 2,
              child: LinearProgressIndicator(
                value: value,
                minHeight: 3,
                backgroundColor: AppTheme.primaryColor.withValues(alpha: 0.12),
                valueColor: AlwaysStoppedAnimation<Color>(context.actionColor),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 左侧那个小环：有 `value` 就是**确定性**进度环（数值变化带补间动画），
  /// 没有就是不确定的转圈。
  Widget _progressRing(double? value) {
    const size = 15.0;
    if (value == null) {
      return SizedBox(
        width: size,
        height: size,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          valueColor: AlwaysStoppedAnimation<Color>(context.actionColor),
          backgroundColor: AppTheme.primaryColor.withValues(alpha: 0.15),
        ),
      );
    }
    // 直接给 CircularProgressIndicator 换 value 是**瞬变**的，
    // 五个源就是五次硬跳；补间一下才像「在走」。
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOut,
      builder: (_, v, __) => SizedBox(
        width: size,
        height: size,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          value: v,
          strokeCap: StrokeCap.round,
          valueColor: AlwaysStoppedAnimation<Color>(context.actionColor),
          backgroundColor: AppTheme.primaryColor.withValues(alpha: 0.15),
        ),
      ),
    );
  }

  /// `12s` / `1:05` / `12:03`。
  static String _formatElapsed(Duration d) {
    final s = d.inSeconds;
    if (s < 60) return '${s}s';
    final m = s ~/ 60;
    final r = s % 60;
    if (m < 60) return '$m:${r.toString().padLeft(2, '0')}';
    return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}';
  }

  /// 状态二：**更新完成**的轻量提示。
  ///
  /// 刻意做得比「更新中」轻：一行、字号更小、浅底 + 细边 + 几乎没有阴影。
  /// 它的职责只是「告诉用户拿到了多少条」，不该像弹窗一样抢注意力。
  Widget _noticePill(({String headline, String? detail}) data) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      constraints: const BoxConstraints(maxWidth: 340),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: context.tokens.isAiry
            ? context.tokens.surface
            : isDark
                ? const Color(0xE61E1E1E)
                : const Color(0xE6FFFFFF),
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        border: Border.all(color: context.borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_rounded, size: 13, color: context.actionColor),
          const SizedBox(width: 5),
          Text(
            data.headline,
            style: TextStyle(
              fontSize: AppTheme.fontSmall,
              fontWeight: FontWeight.w500,
              color: context.textSecondary,
            ),
          ),
          if (data.detail != null) ...[
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                data.detail!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: AppTheme.fontSmall, color: context.textTertiary),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tabs = _tabs;

    return Scaffold(
      // 无缝白底：消息页整体铺白，行与行之间只靠 1px 灰线分隔。
      backgroundColor: context.scaffoldColor,
      body: StyleAtmosphereBackdrop(
        child: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  _buildHeader(),
                  if (!context.tokens.isAiry) const SizedBox(height: 12),
                  _buildFilterChips(),
                  _buildSearchBox(),
                  const SizedBox(height: 4),
                  Expanded(
                    child: _booting
                        ? const Center(
                            child: CircularProgressIndicator(strokeWidth: 2.5))
                        : tabs.isEmpty
                            ? _noChannels(isDark)
                            : PageView.builder(
                                controller: _tabPageController,
                                itemCount: tabs.length,
                                onPageChanged: (i) => _switchTo(i),
                                itemBuilder: (ctx, i) =>
                                    _buildChannelContent(tabs[i]),
                              ),
                  ),
                ],
              ),
              // 浮层：`IgnorePointer` 保证它绝不抢列表的点击 —— 它只是个状态条，
              // 更新中也不该挡着用户去点列表。
              Positioned(
                left: 0,
                right: 0,
                bottom: 20,
                child: IgnorePointer(child: _buildStatusBar()),
              ),
              if (_showAddTip)
                CoachTipOverlay(
                  top: MediaQuery.of(context).padding.top + 138,
                  arrowRightInset: 22,
                  title: S.tr('栏目可以自己加'),
                  message: S.tr('点 ＋ 管理栏目，长按消息可收藏或置顶。点筛选图标只看未读、收藏或关注。'),
                  onDismissed: _dismissAddTip,
                ),
            ],
          ),
        ),
      ),
    );
  }
}


 /// 仅首次可见时闪一下，不使用循环动画，也不改变标签宽度与点击范围。
 class _ChannelGlint extends StatefulWidget {
   const _ChannelGlint({super.key, required this.child});
   final Widget child;
   @override
   State<_ChannelGlint> createState() => _ChannelGlintState();
 }

 class _ChannelGlintState extends State<_ChannelGlint> {
   bool finished = false;
   @override
   Widget build(BuildContext context) {
     if (finished || !TickerMode.of(context) || MediaQuery.disableAnimationsOf(context)) return widget.child;
     return Stack(clipBehavior: Clip.none, children: [
       widget.child,
       Positioned(right: -3, top: 0, child: IgnorePointer(child: ExcludeSemantics(
         child: TweenAnimationBuilder<double>(
           tween: Tween(begin: 0, end: 1),
           duration: const Duration(milliseconds: 1650),
           onEnd: () { if (mounted) setState(() => finished = true); },
           builder: (context, value, child) {
             final pulse = (1 - (value * 2 - 1).abs());
             return Transform.rotate(angle: value * 1.6,
               child: Transform.scale(scale: Curves.easeOut.transform(pulse), child: child));
           },
           child: const Icon(Icons.auto_awesome_rounded, size: 16, color: Color(0xffefa91b)),
         ),
       ))),
     ]);
   }
 }
