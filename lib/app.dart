import 'dart:async';
import 'dart:io' show Platform;
import 'widgets/app_update_notice.dart';
import 'widgets/profile_mask_scope.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import 'widgets/course_day_header.dart' show courseBackgroundInk;
import 'pages/home_page.dart';
import 'pages/weather_page.dart';
import 'pages/notification_page.dart';
import 'pages/toolbox_page.dart';
import 'pages/user_page.dart';
import 'pages/onboarding_page.dart';
import 'pages/course_table_home_page.dart';
import 'services/app_locale.dart';
import 'services/current_tab.dart';
import 'services/nav_prefs.dart';
import 'services/app_update_service.dart';
import 'services/course_storage.dart';
import 'services/login_prefetch_service.dart';
import 'services/onboarding_prefs.dart';
import 'services/legal_consent.dart';
import 'services/storage_service.dart';
import 'services/ui_prefs.dart';
import 'theme/app_theme.dart';
import 'widgets/bisque_drip_chrome.dart';
import 'widgets/edge_magnetic_nav_island.dart';
import 'widgets/lilac_bento_chrome.dart';
import 'widgets/liquid_chrome.dart';
import 'widgets/liquid_glass_tab_bar.dart';
import 'widgets/pressable.dart';
import 'widgets/stub_club_chrome.dart';
import 'widgets/tie_dye_patchwork.dart';

/// 小组件点击 → 切 Tab 的全局桥（2026-10-12，v1.7.0 改为按页面身份寻址）。
///
/// 为什么需要它：小组件被点击时 App 可能刚冷启动，那时 [MainApp] 还没 build 完，
/// 外部拿不到它的 State 去切 Tab。这里由 [MainApp] 在 initState 注册回调，
/// 监听方（本文件 [_MainAppState._handleWidgetClick]）只管调用，不关心时序。
///
/// 🔴 v1.7.0：底部导航项可隐藏 / 可排序之后，**下标不再稳定**
///    （隐藏一项，后面的全部前移）→ 原来写死的 `courseIndex = 2` 会跳错页。
///    现在一律传 [NavPage] 身份，由 MainApp 自己算当前下标。
class AppTabs {
  AppTabs._();

  static void Function(NavPage page)? switchTo;


  /// 用户**当前正在看**的页（预热阶段不算）。
  ///
  /// 页面用它判断「一次性引导弹窗现在该不该弹」——
  /// App 启动会预热所有 Tab（消除切页闪烁），
  /// 引导若在 initState 触发就会在启动时误弹。
  static NavPage currentPage = NavPage.home;

  /// 请求切换到某页。目标页被用户隐藏时不生效（它不在导航里，翻不过去）。
  static void go(NavPage page) => switchTo?.call(page);

  /// 小组件点击 → 直达课表页。
  static void goCourse() => go(NavPage.course);

  /// 小组件点击 → 服务页 / 我的页。
  static void goService() => go(NavPage.service);
  static void goUser() => go(NavPage.user);

  /// 「打开倒数日」的一次性请求（2026-11-04）。
  ///
  /// 桌面上倒数日组件被点击时，原生只给一个 `homewidget://countdown`，
  /// 而倒数日页挂在「服务」页的工具列表里 —— 和其他小组件使用同一种
  /// 处境：信号由 `route()` 置位，由服务页在可见时消费并 push 页面。
  /// 用一次性布尔而不是「每次 goService 都开」，否则用户点「服务」Tab
  /// 也会被弹一次倒数日。
  static bool pendingOpenCountdown = false;

  /// 「打开考试查询」的一次性请求（2026-11-05，用户 m24495 #2）。
  ///
  /// 桌面上「考试倒计时」组件原来只切到服务页（`goService()`），用户还得
  /// 自己找入口 —— 这不叫「跳转到对应页面」。改成置位 + 由服务页消费后
  /// 直接推 `ExamQueryPage`（走 `ToolNavigator.open` 复用登录闸门与埋点）。
  static bool pendingOpenExam = false;

  /// 「打开一卡通余额详情」的一次性请求（2026-11-05，用户 m24495 #2）。
  ///
  /// 原来是 `goUser()`（我的页），但余额详情是 `CardBalancePage`，
  /// 不在「我的」页里。改走服务页消费，与 exam 同一条路径。
  static bool pendingOpenCard = false;

  /// 「打开邀请页」的一次性请求（2026-11-18 深链）。
  ///
  /// 邀请落地页的「打开 App」走 `xiyuan://invite?c=<码>`：原生把完整 URI
  /// 交给 Dart，Dart 先把 code 存进待填码，再切到「我的」页并由它消费后
  /// 直接打开邀请页（邀请页 initState 本来就会读待填码）。
  static bool pendingOpenInvite = false;

  /// 「倒数日组件点某一格 → 直接弹该槽的新建框」（2026-11-05，用户 m24495 #3）。
  ///
  /// 原生侧每个槽位挂 `homewidget://countdown?slot=N`，这里把 N 带过去。
  /// -1 = 没带槽位（老的整卡点击），走原来的「打开倒数日页」。
  static int pendingCountdownSlot = -1;
}

class MainApp extends StatefulWidget {
  const MainApp({super.key});

  @override
  State<MainApp> createState() => _MainAppState();
}

class _MainAppState extends State<MainApp> with TickerProviderStateMixin {
  bool _openingWeather=false;
  bool _openingHiddenTool = false;
  /// 小组件点击订阅（dispose 时取消）。
  StreamSubscription<Uri?>? _widgetSub;

  /// **切页淡入**控制器。
  ///
  /// ⚠️ 只能用于 **opacity**：Flutter 的 `RenderOpacity` 只改
  ///    `OpacityLayer.alpha`，子树一个像素都不重画 → **不会重新栅格化文字**。
  ///
  /// 🚫 绝对不能改用 scale / translate / 位移：
  ///    `RenderTransform` 会把**分数偏移**直接加到 paint offset 上
  ///    （Flutter 框架层没有像素对齐），文字按新的亚像素位置重画 →
  ///    肉眼看到「抖一下」。这正是 2026-10-30 移除整页过渡的原因。
  late final AnimationController _pageFadeCtrl;

  /// 淡入动画时长。短一点更有「利落」感，长一点更「柔和」。
  static const Duration _pageFadeDuration = AppTheme.durBase;

  /// 当前页（**页面身份**，不是下标 —— 见 [AppTabs] 的说明）。
  NavPage _current = NavPage.home;
  int _navDragIndex = 0;
  double _navDragStartX = 0;
  bool _navDragMoved = false;


  final _homeKey = GlobalKey<HomePageState>();
  final _profileMasked = ValueNotifier(false);

  /// 页面实例按身份存（顺序变了也不用重建）。
  late final Map<NavPage, Widget> _pages;

  /// 每个页面一个入场动画控制器，同样按身份存。
  late final Map<NavPage, AnimationController> _controllers;

  /// 已经访问过的页面（懒加载）：未访问的页保持空占位，避免启动瞬间把所有页
  /// 一起初始化（各自的网络请求 / 弹窗会挤在同一时刻）。
  /// 访问过一次后永久保活，切 Tab 不再销毁重建 State。
  final Set<NavPage> _visited = <NavPage>{};

  @override
  void initState() {
    super.initState();
    // 语言切换：MaterialApp 重建不一定会重建本页（home 是 const 实例），
    // 这里自己监听一次，保证底栏标签立即换语言。
    AppLocale.notifier.addListener(_onLocaleChanged);
    // 背景设置异步加载完成 / 用户改背景时，重算导航栏透明态
    CourseStorage.bgRevision.addListener(_onBgChanged);
    _pages = <NavPage, Widget>{
      NavPage.home: HomePage(key: _homeKey),
      NavPage.message: const NotificationPage(),
      NavPage.course: const CourseTableHomePage(),
      NavPage.service: const ToolboxPage(),
      NavPage.user: const UserPage(),
    };
    _controllers = <NavPage, AnimationController>{
      for (final p in NavPage.values)
        p: AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 300),
        ),
    };
    // v1.7.1：进入 App 的**实际初始页 = 用户排在最前面的那一页**。
    //  · 导航没动过 → 还是首页（老行为完全不变）；
    //  · 首页被挪到后面 / 被隐藏 → 就以当前排第一的那页作为进入页，
    //    不再硬回首页（那样会「一进来就跳到中间那格」，和用户排的顺序对着干）。
    // NavPrefs 在 main() 里已 await 加载过，这里读到的一定是用户的真实布局。
    _current = NavPrefs.initialPage;
    AppTabs.currentPage = _current;
    CurrentTab.set(_navRef(_current));
    _visited.add(_current);
    _controllers[_current]!.value = 1.0;

    // 切页淡入控制器：只驱动 opacity。
    _pageFadeCtrl = AnimationController(
      vsync: this,
      duration: _pageFadeDuration,
      value: 1.0,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      CurrentTab.notifyEntered(_navRef(_current));
    });
    // 用户在设置页改了导航（隐藏 / 排序 / 侧边磁吸切换）→ 立即重排导航
    NavPrefs.notifier.addListener(_onNavLayoutChanged);
    NavPrefs.modeNotifier.addListener(_onNavModeChanged);
    // 2026-10-18 用户要求：**删除免责声明弹窗**（不再在启动时弹）。
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoUpdateCourseTable());
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootGate());
    _registerTabBridge();
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleWidgetClick());
    // 🔴 预热全部 Tab（2026-10-30 六次自检）。
    //
    // 之前未访问过的页面用 SizedBox.shrink() 占位，**切过去时才第一次构建** →
    // initState → 空列表 → 数据到达 → 内容「从无到有」地跳一下，
    // 表现为消息列表、课表课程块、余额卡片在切页瞬间闪烁。
    //
    // 现在首帧后一次性把所有页面建好并保活：
    //   · 切页时页面已有内容 → 无「空 → 满」的跳变；
    //   · IndexedStack 本来就只绘制当前页，其余页不产生绘制开销。
    WidgetsBinding.instance.addPostFrameCallback((_) => _prewarmPages());
  }

  /// 启动闸门：第一次打开先走「快速开始」，走完直接去登录页。
  ///
  /// 为什么把它排在隐私弹窗前面：引导的最后一步就是「同意并去登录」，
  /// 同意在那一步落盘 —— 再弹一次同样的弹窗只会让人以为刚才没生效。
  /// 老用户（已走过引导）仍然会命中后面的隐私检查，行为和原来一致。
  Future<void> _bootGate() async {
    if (!mounted) return;
    var done = await OnboardingPrefs.isDone();
    if (!mounted) return;
    // 老用户升级上来也走一遍：这次是「介绍新版本」的机会，
    // 而且第二步是他自己动手排标签，不是被动看广告。
    if (!mounted) return;
    if (!done) {
      final finished = await Navigator.of(context).push<bool>(
        PageRouteBuilder<bool>(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 340),
          pageBuilder: (_, animation, __) => FadeTransition(
            opacity: animation,
            child: const OnboardingPage(),
          ),
        ),
      );
      if (!mounted) return;
      // 用户按返回键退出引导：这次先按老流程走，下次启动再引导。
      if (finished == true) {
        // 最终落在登录页（也就是「我的」）。
        AppTabs.go(NavPage.user);
      }
    }
    if (!mounted) return;
    final accepted = await LegalConsentService.ensureConsent(context);
    if (!mounted) return;
    if (!accepted) {
      await SystemNavigator.pop();
      return;
    }
    if (Platform.isAndroid) {
      await AppUpdateNotice.onStartup(context);
      if (mounted) {
         try {
           await AppUpdateService.checkAndPrompt(context);
         } catch (e) {
           debugPrint('在线更新检查失败: ${e.runtimeType}');
         }
       }
      // 首页可能并非默认页，保留启用状态供首次切回首页时使用。
       if (mounted) {
         setState(() {
           _pages[NavPage.home] = HomePage(key: _homeKey, guidesReady: true);
         });
       }
    }
  }

  /// 导航布局变化（设置页里改的）：重绘即可；若**当前页被隐藏了**，
  /// 还要把落点挪到仍然可见的第一页，否则 IndexedStack 找不到当前页。
  void _onNavLayoutChanged() {
    if (!mounted) return;
    final visible = NavPrefs.visible;
    if (visible.contains(_current)) {
      setState(() {});
      return;
    }
    _controllers[_current]!.reverse();
    setState(() {
      _current = visible.first;
      _visited.add(_current);
    });
    _controllers[_current]!.forward();
  }

  /// 小组件点击直达课表（2026-10-12；2026-11-03 修「点了没反应」）。
  ///
  /// ## 为什么单靠 home_widget 插件不够（这是 bug 的真根因）
  ///
  /// 插件的 `HomeWidgetPlugin.onNewIntent` 只做一件事：
  /// ```kotlin
  /// override fun onNewIntent(intent: Intent): Boolean {
  ///   receiver?.onReceive(context, intent)
  ///   return receiver != null
  /// }
  /// ```
  /// 而 `receiver` 只在 Dart 侧 `HomeWidget.widgetClicked.listen` 订阅之后才创建。
  /// 冷启动那一刻订阅还没建立（它在本方法的末尾），`receiver == null` →
  /// **点小组件打开 App 后什么都没发生**，用户看到的就是「点了不跳转」。
  ///
  /// ## 现在的两条腿
  ///
  ///  · 原生侧 `MainActivity` 自己兜住：`configureFlutterEngine` 里先把
  ///    `intent.data` 记进 `pendingLaunchRoute`，`onNewIntent` 再补一次，
  ///    通过 `wxxy/launch_route` 通道询问（`getInitialRoute` / `routeChanged` 事件）。
  ///  · 插件监听继续保留：它覆盖「热路径上恰好订阅已建立」的情况，
  ///    两条路都路由到同一个 [route]，重复调用 [AppTabs.go] 是幂等的。
  Future<void> _handleWidgetClick() async {
    // 🔴 2026-11-04 修 P0：这条路由以前只读 `uri.host`，而原生侧
    //    `MainActivity.captureLaunchRoute()` 把 `homewidget://exam`
    //    归一化成了**裸串** `"exam"`。`Uri.parse("exam").host` 是空串，
    //    于是永远落进 default → 一律跳课表页。
    //    更糟的是顺序：`onNewIntent` 里 `super.onNewIntent()` 先让
    //    home_widget 插件下发完整的 `homewidget://exam`（Dart 正确跳「服务」），
    //    随后原生又把裸串推过来，把页面**覆盖回课表页** ——
    //    用户看到的就是「点考试 / 一卡通小组件没反应」。
    //
    //    修法：host 与 path 都认。这样同时兼容
    //      · 新版原生（完整 `homewidget://exam`）
    //      · 已装的旧包（裸串 `exam`，path = "exam"）
    //      · 插件腿（完整 URI）
    void route(Uri? uri) {
      if (!mounted || uri == null) return;
      // xiyuan://invite?c=XXXXXXXX：邀请落地页「打开 App」深链。
      // 先把码落到待填缓存，再由「我的」页消费 pendingOpenInvite 打开邀请页。
      if (uri.scheme == 'xiyuan' && uri.host == 'invite') {
        final code = (uri.queryParameters['c'] ?? '').trim().toUpperCase();
        if (code.length == 8) {
          unawaited(StorageService.saveInvitePendingCode(code));
        }
        AppTabs.pendingOpenInvite = true;
        AppTabs.goUser();
        return;
      }
      final target = uri.host.isNotEmpty ? uri.host : uri.path;
      if (target.isEmpty) return; // 空 Uri() 不当成「打开课表」
      // 极简或自定义布局隐藏了服务页时，没有监听器能消费待跳转信号。
      // 在当前页上打开工具，返回时仍保留用户原来的布局和位置。
      if (!NavPrefs.visible.contains(NavPage.service) &&
          const {'exam', 'card', 'countdown'}.contains(target)) {
        if (_openingHiddenTool) return;
        _openingHiddenTool = true;
        final slot = int.tryParse(uri.queryParameters['slot'] ?? '') ?? -1;
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted) return;
          try {
            await ToolboxPage.openWidgetTool(context, target, slot);
          } finally {
            _openingHiddenTool = false;
          }
        });
        WidgetsBinding.instance.ensureVisualUpdate();
        return;
      }
      switch (target) {
        case 'weather':
          if (_openingWeather) return;
          _openingWeather = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const WeatherPage()))
                .whenComplete(() => _openingWeather = false);
          });
          WidgetsBinding.instance.ensureVisualUpdate();
          return;
        case 'exam':
          // 2026-11-05（用户 m24495 #2）：考试组件应直达「考试查询」页，
          // 不能只切到服务页让用户自己找。
          AppTabs.goService();
          AppTabs.pendingOpenExam = true;
          return;
        case 'card':
          // 2026-11-05（用户 m24495 #2）：一卡通组件应直达「卡片详情」页。
          // 原先进「我的」页，而详情页根本不在那里。
          AppTabs.goService();
          AppTabs.pendingOpenCard = true;
          return;
        case 'countdown': {
          // 2026-11-05（用户 m25800）：倒数日 1/2 分别管理。
          // 点击桌面组件不再走旧 slot 信号，而是直接打开倒数日页并指定组件槽位。
          final slot = int.tryParse(uri.queryParameters['slot'] ?? '') ?? -1;
          AppTabs.goService();
          AppTabs.pendingOpenCountdown = true;
          AppTabs.pendingCountdownSlot = slot;
          return;
        }
        default:
          AppTabs.goCourse();
      }
    }

    // ---- 腿 1：原生通道（冷启动可靠路径）----
    try {
      const channel = MethodChannel('wxxy/launch_route');
      // 先注册事件：setMethodCallHandler 必须在 invokeMethod 之前，
      // 否则原生侧 onNewIntent 主动推的 routeChanged 会丢。
      channel.setMethodCallHandler((call) async {
        if (call.method == 'routeChanged') {
          final raw = call.arguments;
          if (raw is String && raw.isNotEmpty) route(Uri.parse(raw));
        }
        return null;
      });
      final initial = await channel.invokeMethod<String>('getInitialRoute');
      if (initial != null && initial.isNotEmpty) route(Uri.parse(initial));
    } catch (_) {
      // 通道缺失（老安装包 / 非 Android）不影响下面那条腿
    }

    // ---- 腿 2：插件（热路径兜底）----
    try {
      final initial = await HomeWidget.initiallyLaunchedFromHomeWidget();
      route(initial);
      // 🔴 订阅必须保存并在 dispose 里取消：MainApp 被重建时
      //    旧订阅仍在 → 点一次小组件会触发多次 route（重复切 Tab）。
      _widgetSub?.cancel();
      _widgetSub = HomeWidget.widgetClicked.listen(route);
    } catch (_) {
      // 拿不到就算了：最多是点了小组件只打开 App 首页，不影响其它功能
    }
  }

  /// 「进入 App 自动更新课表」（开关在课表设置页，**默认开**）。
  ///
  /// 为什么挂在这里而不是课表页：课表页是 IndexedStack 里的**懒加载** Tab，
  /// 要等用户第一次点「课表」才初始化。挂在那里就变成「第一次点开课表才更新」，
  /// 不是「进入 App 就更新」。挂在这里才算数。
  ///
  /// **全程静默**：还没登录、教务系统 00:00-6:00 关闭、网络不通 —— 都会失败，
  /// 这些都不该在启动时弹东西打扰用户；失败也**不会**动已有课表
  /// （CourseSyncService 里挡着「失败≠空」）。
  Future<void> _autoUpdateCourseTable() async {
    try {
      if (!mounted) return;
      await LoginPrefetchService.selected(ProviderScope.containerOf(context,listen:false));
    } catch (_) {
      // 静默：自动同步失败不影响任何功能，用户随时可用课表页刷新键手动同步
    }
  }


  // 2026-10-18：免责声明弹窗按用户要求**整段删除**（连同「不再提醒」的读写入口）。

  @override
  void dispose() {
    AppLocale.notifier.removeListener(_onLocaleChanged);
    _widgetSub?.cancel();
    _widgetSub = null;
    _profileMasked.dispose();
    _pageFadeCtrl.dispose();
    CourseStorage.bgRevision.removeListener(_onBgChanged);
    NavPrefs.notifier.removeListener(_onNavLayoutChanged);
    NavPrefs.modeNotifier.removeListener(_onNavModeChanged);
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// 首帧后预热所有 Tab：一次性把未访问过的页面也加入 [_visited]。
  ///
  /// 用 [Future.delayed] 再错开一拍：不要和首帧的渲染抢同一帧，
  /// 否则首屏会掉帧。
  Future<void> _prewarmPages() async {
    // 🔴 分批预热：每 400ms 建一个 Tab。
    //
    // 一次性全建 → 各页 initState 同时发起请求（网络风暴 + 首屏卡）；
    // 分批建 → 请求错开，且**页面内容在用户切过去之前就已经渲染好**，
    // 切页时是「硬切到已就绪的内容」，不会有「空 → 满」的闪动。
    for (final p in NavPage.values) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (!mounted) return;
      if (_visited.contains(p)) continue;
      setState(() {
        _visited.add(p);
      });
    }
  }

  /// NavPage → 不依赖 app.dart 的轻量枚举（供 CurrentTab 使用）。
  static NavPageRef _navRef(NavPage p) {
    switch (p) {
      case NavPage.home:
        return NavPageRef.home;
      case NavPage.message:
        return NavPageRef.message;
      case NavPage.course:
        return NavPageRef.course;
      case NavPage.service:
        return NavPageRef.service;
      case NavPage.user:
        return NavPageRef.user;
    }
  }

  void _onLocaleChanged() {
    if (mounted) setState(() {});
  }

  void _onTap(NavPage page) {
    if (page == _current) return;
    _controllers[_current]!.reverse();
    setState(() {
      _current = page;
      _visited.add(page);
    });
    AppTabs.currentPage = page;
    _controllers[_current]!.forward();
    // 页面淡入：只改 opacity（不重栅格化文字），给切页一点「质感」。
    _pageFadeCtrl.forward(from: 0);
    // 通知目标页「用户真正进来了」→ 一次性引导在这里弹（而非 initState）。
    //
    // 等懒加载的目标页注册监听后，再通知它处理深链。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      CurrentTab.notifyEntered(_navRef(page));
    });
    // 切回首页时重新加载待办并播放一次入场。
    if (page == NavPage.home) {
      _homeKey.currentState?.onHomeTabResumed();
    }
  }

  /// 小组件点击直达课表（2026-10-12）：把切 Tab 的能力暴露出去。
  ///
  /// 桌面小组件被点击时，App 冷启动或从后台唤起，main.dart 收到
  /// home_widget 的 URI 后调 [AppTabs.goCourse] → 这里切到课表 Tab。
  /// 与 [_onTap] 走同一套逻辑（保活 + 动画），不另开一条路径。
  void _registerTabBridge() {
    AppTabs.switchTo = (page) {
      if (!mounted) return;
      // 该页被用户隐藏了 → 没有对应的导航项，翻不过去，静默忽略
      if (!NavPrefs.visible.contains(page)) return;
      if (page == _current) {
        setState(() => _visited.add(page));
        // 🔴 2026-11-03：已在当前页时也必须广播一次。
        //   例如邀请深链在「我的」页也需被消费。
        //   同样延后一帧，理由见 _onTap。
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          CurrentTab.notifyEntered(_navRef(page));
        });
        return;
      }
      _onTap(page);
    };
  }

  void _onNavModeChanged() {
    if (mounted) setState(() {});
  }

  /// 导航栏底色：课表页有自定义背景色时跟着染，其余页面用默认底色。
  void _onBgChanged() {
    if (mounted) setState(() {});
  }

  Color _navBackground(BuildContext context, NavPage current) {
    if (context.tokens.isAiry) return context.surfaceColor;
    final base = context.designStyle.isClassic &&
            context.isDark &&
            AppTheme.backgroundDarkNotifier.value == null
        ? AppTheme.surfaceDark
        : context.scaffoldColor;
    if (current != NavPage.course) return base;
    final c = CourseStorage.backgroundColorCache;
    return c == null ? base : Color.alphaBlend(Color(c), base);
  }

  Widget _buildBottomNav(
    BuildContext context, {
    required List<NavPage> visible,
    required NavPage current,
    required bool navClear,
  }) {
    final t = context.tokens;
    switch (t.navStyle) {
      case DesignNavStyle.nativeFloatingGlass:
        if (t.isNativeGlass) {
          return LiquidGlassTabBar(
            visible: visible,
            current: current,
            onSelect: _onTap,
          );
        }
        return LiquidChromeDock(
          visible: visible,
          current: current,
          onSelect: _onTap,
        );
      case DesignNavStyle.evenKeelFloatingDock:
        return TieDyePatchworkDock(
          visible: visible,
          current: current,
          controllers: _controllers,
          onSelect: _onTap,
        );
      case DesignNavStyle.bisqueDripFloatingPill:
        return BisqueDripDock(
          visible: visible,
          current: current,
          onSelect: _onTap,
        );
      case DesignNavStyle.stubClubInkSlab:
        return StubClubDock(
          visible: visible,
          current: current,
          onSelect: _onTap,
        );
      case DesignNavStyle.lilacBentoInkCapsule:
        return LilacBentoDock(
          visible: visible,
          current: current,
          onSelect: _onTap,
        );
      case DesignNavStyle.stompboxBrutalistSlab:
        return _buildStompboxNav(
          context,
          visible: visible,
          current: current,
          navClear: navClear,
        );
      case DesignNavStyle.classicDocked:
        return _buildClassicDockedNav(
          context,
          visible: visible,
          current: current,
          navClear: navClear,
        );
    }
  }

  /// Stompbox Gig 粗野海报底栏：选中项拉宽为黑底黄字块，其余为黑框白方格。
  Widget _buildStompboxNav(
    BuildContext context, {
    required List<NavPage> visible,
    required NavPage current,
    required bool navClear,
  }) {
    final t = context.tokens;
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final outerBg =
        navClear ? Colors.transparent : _navBackground(context, current);
    final borderColor =
        t.isDark ? const Color(0xFFF4F0E4) : DesignTokens.stompboxInk;
    final activeBg =
        t.isDark ? DesignTokens.stompboxYellow : DesignTokens.stompboxInk;
    final activeFg =
        t.isDark ? DesignTokens.stompboxInk : DesignTokens.stompboxYellow;

    return Container(
      color: outerBg,
      padding: EdgeInsets.fromLTRB(14, 6, 14, bottomInset + 10),
      child: SizedBox(
        height: 52,
        child: Row(
          children: [
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                flex: visible[i] == current ? 2 : 1,
                child: Semantics(
                  button: true,
                  selected: visible[i] == current,
                  label: S.t('nav_${visible[i].id}'),
                  excludeSemantics: true,
                  onTap: () => _onTap(visible[i]),
                  child: GestureDetector(
                    onTap: () => _onTap(visible[i]),
                    behavior: HitTestBehavior.opaque,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      margin: const EdgeInsets.only(right: 3, bottom: 3),
                      decoration: BoxDecoration(
                        color: visible[i] == current ? activeBg : t.surface,
                        border: Border.all(color: borderColor, width: 2.4),
                        boxShadow: [
                          BoxShadow(
                            color: borderColor,
                            offset: const Offset(3, 3),
                            blurRadius: 0,
                          ),
                        ],
                      ),
                      child: Center(
                        child: visible[i] == current
                            ? Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(visible[i].activeIcon,
                                      size: 20, color: activeFg),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      S.t('nav_${visible[i].id}'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w900,
                                        color: activeFg,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : Icon(
                                visible[i].icon,
                                size: 22,
                                color: t.ink,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 经典默认底栏（100% 保持原样）。
  Widget _buildClassicDockedNav(
    BuildContext context, {
    required List<NavPage> visible,
    required NavPage current,
    required bool navClear,
  }) {
    final t = context.tokens;
    return Container(
      decoration: BoxDecoration(
        color: navClear ? Colors.transparent : _navBackground(context, current),
        border: t.isAiry && !navClear
            ? Border(top: BorderSide(color: t.hairline))
            : null,
        boxShadow: navClear || t.isAiry
            ? const []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 20,
                  offset: const Offset(0, -4),
                ),
              ],
      ),
      child: SafeArea(
        child: SizedBox(
          height: t.isAiry ? 60 : 56,
          child: LayoutBuilder(
            builder: (context, box) {
              final itemW = box.maxWidth / visible.length;
              final index = visible.indexOf(current);
              final isDark = Theme.of(context).brightness == Brightness.dark;
              final ink = navClear ? courseBackgroundInk(context) : null;
              final active = ink ?? context.actionColor;
              final indicator =
                  t.isAiry ? (itemW - 8).clamp(0.0, 48.0) : itemW - 12;
              final inactive =
                  ink?.withValues(alpha: .70) ?? context.textSecondary;

              void switchToX(double x) {
                final target = (x / itemW).floor().clamp(0, visible.length - 1);
                if (target == _navDragIndex) return;
                _navDragIndex = target;
                _onTap(visible[target]);
              }

              return Listener(
                onPointerDown: (event) {
                  _navDragIndex = index;
                  _navDragStartX = event.localPosition.dx;
                  _navDragMoved = false;
                },
                onPointerMove: (event) {
                  final dx = event.localPosition.dx - _navDragStartX;
                  if (!_navDragMoved && dx.abs() < 18) return;
                  _navDragMoved = true;
                  switchToX(event.localPosition.dx);
                },
                onPointerUp: (_) {
                  _navDragMoved = false;
                },
                onPointerCancel: (_) {
                  _navDragMoved = false;
                },
                child: Stack(
                  children: [
                    AnimatedPositioned(
                      duration: UiPrefs.dur(AppTheme.durSlow),
                      curve: AppTheme.curveStandard,
                      left: itemW * index + (itemW - indicator) / 2,
                      top: t.isAiry ? 6 : 5,
                      bottom: t.isAiry ? 24 : 5,
                      width: indicator,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: t.isAiry
                              ? t.accentWash
                              : active.withValues(alpha: isDark ? .14 : .08),
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: Row(
                        children: <Widget>[
                          for (final p in visible)
                            Expanded(
                              child: _NavButton(
                                page: p,
                                activeColor: active,
                                inactiveColor: inactive,
                                selected: p == current,
                                controller: _controllers[p]!,
                                onTap: _onTap,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 导航项的顺序 / 显隐完全由 NavPrefs 决定（设置页改完立即生效）。
    final visible = NavPrefs.visible;
    // 兜底：当前页万一不在可见集合里（极端时序），落位到第一页而不是越界崩溃。
    final current = visible.contains(_current) ? _current : visible.first;
    // 课表页 + 背景图：导航栏透明，并让 body 延伸到导航栏下方，
    // 这样背景图才能真正透上来（否则透明只会露出 Scaffold 底色）
    // 课表页有任何自定义背景（图或纯色）都让 body 延伸到导航栏下方 ——
    // 纯色时导航栏要「带点透」，不延伸的话透明只会露出同色底、看不出效果
    final hasColorBg = CourseStorage.backgroundColorCache != null;
    final navClear = current == NavPage.course &&
        (CourseStorage.backgroundImageCache.isNotEmpty || hasColorBg);
    final useEdgeIsland = NavPrefs.useEdgeMagneticIsland;
    final bodyStack = IndexedStack(
        index: visible.indexOf(current),
        // 未访问过的页面用空占位（懒加载），访问过的一直保活（不重建 State）。
        //
        // 🔴 **所有页的结构必须完全一致**（都套 AnimatedBuilder + Opacity）。
        //    如果写成「当前页套动画、其它页不套」，切页时该页在元素树里的
        //    位置会变（从直接子节点变成 AnimatedBuilder 的 child）→
        //    Flutter 会**销毁并重建**它的 State → 页面重新请求数据、
        //    滚动位置丢失、列表闪一下 —— 正是 IndexedStack 要避免的。
        //    现在结构恒定，只有 opacity 数值在变。
        children: <Widget>[
          for (final p in visible)
            KeyedSubtree(
              key: ValueKey((p, AppLocale.current)),
              child: _visited.contains(p)
                  // 🔴 2026-11-04 审查 P2：IndexedStack 会把**所有**已访问页
                  //    保留在树里（只是不绘制），它们的 `Timer.periodic`、
                  //    `AnimationController`、轮播仍然照跑 —— 冲突格即使不在
                  //    前台也每 3 秒 setState 一次，一直耗电。
                  //    `TickerMode` 只停 `Ticker`（动画），周期 Timer 不会停，
                  //    所以这里用 `TickerMode` 停动画 + 显式传 `active`
                  //    让页面自己决定要不要挂定时器。
                  ? TickerMode(
                      enabled: p == current,
                      child: AnimatedBuilder(
                      animation: _pageFadeCtrl,
                      builder: (context, child) {
                        // 切页时保留同一层 Opacity，避免重建后台页。
                        // 当前页做一次「落定」淡入。
                        // 下限取 0.55 而不是 0：opacity 为 0 时 RenderOpacity
                        // 会判定 paintsChild==false 而**跳过整棵子树绘制**，
                        // 那一帧是空白 → 反而更闪。
                        final v = Curves.easeOutCubic.transform(_pageFadeCtrl.value);
                        return Opacity(
                          opacity: p == current ? 0.55 + 0.45 * v : 1.0,
                          child: child,
                        );
                      },
                        child: _pages[p],
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
        ],
      );
    return Scaffold(
      extendBody: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          ProfileMaskScope(masked: _profileMasked, child: bodyStack),
          if (useEdgeIsland)
            EdgeMagneticNavIsland(
              enableIdleBreathing: !UiPrefs.motionOff && !MediaQuery.disableAnimationsOf(context),
              visible: visible,
              current: current,
              onSelect: _onTap,
            ),
        ],
      ),
      bottomNavigationBar: useEdgeIsland
          ? null
          : _buildBottomNav(
              context,
              visible: visible,
              current: current,
              navClear: navClear,
            ),
    );
  }
}

class _NavButton extends StatelessWidget {
  final NavPage page;
  final bool selected;
  final Color activeColor;
  final Color inactiveColor;
  final AnimationController controller;
  final ValueChanged<NavPage> onTap;

  const _NavButton({
    required this.page,
    required this.selected,
    required this.activeColor,
    required this.inactiveColor,
    required this.controller,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final labelSize = t.style == AppDesignStyle.native
        ? 10.0
        : AppTheme.fontCaption;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        // 弹性缩放：overshoot 一下再回落，比线性放大更有弹性。
        final v = controller.value;
        final scale = 1.0 + (Curves.easeOutBack.transform(v.clamp(0, 1)) * 0.14);
        return Pressable(
          onTap: () => onTap(page),
          scale: 0.92,
          child: SizedBox(
            width: double.infinity,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Transform.scale(
                  scale: scale,
                  child: Icon(
                    selected ? page.activeIcon : page.icon,
                    color: selected
                        ? (t.isAiry ? t.actionInk : activeColor)
                        : inactiveColor,
                    size: 24,
                  ),
                ),
                const SizedBox(height: 4),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      S.t('nav_${page.id}'),
                      style: TextStyle(
                        fontSize: labelSize,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? activeColor : inactiveColor,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
