import 'widgets/ink_drop_theme_flip.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app.dart';
import 'services/control_service.dart';
import 'services/course_reminder_service.dart';
import 'repositories/todo_repository.dart';
import 'services/home_prefs.dart';
import 'services/app_locale.dart';
import 'services/ui_prefs.dart';
import 'services/nav_prefs.dart';
import 'services/notification_service.dart';
import 'services/storage_service.dart';
import 'services/seed_data.dart';
import 'services/widget_sync_service.dart';
import 'theme/app_theme.dart';
import 'widgets/hand_drawn_backgrounds.dart';
import 'widgets/tap_haptics.dart';
import 'services/campus_net_monitor.dart';
import 'services/net_mode.dart';
import 'services/background_reschedule.dart' as background;
import 'services/frame_trace.dart';

// BootReceiver 使用默认根库查找入口，单独在被导入的文件中保留符号无法启动。
@pragma('vm:entry-point')
Future<void> notificationRescheduleEntrypoint() async {
  WidgetsFlutterBinding.ensureInitialized();
  final success = await background.rescheduleReminders();
  await const MethodChannel('pocket/reminder_boot')
      .invokeMethod<void>('finished', success);
}

/// 全局路由观察者，用于页面恢复时刷新数据
final RouteObserver<ModalRoute> routeObserver = RouteObserver<ModalRoute>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FrameTrace.install();
  // 本地通知初始化异步执行，不阻塞首帧（所有调度/取消入口通过 _ensureReady() 单飞等待，
  // 首页通过 pendingTodoId ValueNotifier 监听冷启动点击 payload，不会丢失）。
  unawaited(NotificationService.init());
  // 首帧之前只取一次 SharedPreferences 实例，同步恢复导航/首页布局/外观/语言，
  // 消除 15 次串行 await 与重复系统栏样式调用，同时保持首帧零闪烁。
  SharedPreferences? bootPrefs;
  try {
    bootPrefs = await SharedPreferences.getInstance();
  } catch (_) {}
  try {
    await NavPrefs.ensureLoaded(bootPrefs);
  } catch (_) {
    // 导航布局读失败：退回出厂顺序，不阻断启动
  }
  try {
    await HomePrefs.ensureLoaded(bootPrefs);
  } catch (_) {
    // 首页板块显隐读失败：退回全显示，不阻断启动
  }
  try {
    await loadAppearance(bootPrefs);
  } catch (_) {
    // 外观读失败：退回默认主题（会有一帧默认色，但不白屏）
  }
  // 首次启动把内置爬取快照写进本地档案，严格按「老键迁移 → 种子补齐」顺序在后台执行，
  // 不阻塞首帧；消息源读档前自动等待 SeedData.waitReady() 完成。
  unawaited(SeedData.startBackground());
  // 桌面小组件合批同步：今日课表 + 信息型组件合并触发一次原生 renderNow()
  unawaited(WidgetSyncService.syncAllOnStartup());
  // v2.2.21 上课提醒：启动时重排未来 7 天课程提醒（后台执行，不阻塞启动）
  CourseReminderService.rescheduleAll(force: false);
  // 启动只重排提醒。通知权限由用户在引导或开启提醒时主动申请。
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  // 🔴 2026-11-04 审查 P2：这里原来是 `_setSystemUI` + 匿名闭包 listener，
  //    与 `app_theme.dart` 的 `_setSystemOverlay` 是**两套重复实现**（后者已经
  //    被 `AppTheme.setMode` 内部调用）。两套并存的问题是：背景色变了只有
  //    后者知道，前者永远按 121212/白 画。现在统一收口到 AppTheme，
  //    这一行只是先按当前模式铺一次初始值。
  AppTheme.refreshSystemOverlay();
  // 校园网状态改为全局监控：重连后 60s 内自动更新
  CampusNetMonitor.instance.start();
  // 内网路径探测：**进 App 探一次**（直连 / 校外网关 / 都不通），
  // 不 await —— 探测最多几秒，不能挡住首屏。结果由 NetMode.notifier 广播。
  NetMode.bind(); // 全局监听校园网变化（不依赖首页卡片是否挂载）
  NetMode.probe();
  // 控制台预热：启动后先做设备登记与版本检查；完成学校登录后才会发送学号伪名、建立账号会话。
  unawaited(ControlService.warmUp());
  runApp(const ProviderScope(child: XiYuanToolboxApp()));
}

/// 首帧之前把**外观相关**的全部设置读进来。
///
/// 🔴 2026-11-04 审查 P1：这些值原来只在 `_XiYuanToolboxAppState.initState`
/// 里异步加载，`runApp` 前一次都没读过 —— 于是深色 / 自定义背景 / 自定义
/// 主题色用户每次冷启动先看到一帧白底墨黑，再整树跳变，夜间非常刺眼。
///
/// 放在 `main()` 里 `await` 是为了让 `MaterialApp` 的**第一帧**就是最终外观。
/// 代价是启动时多几十毫秒的读盘（全是 SharedPreferences，无网络）。
Future<void> loadAppearance([SharedPreferences? prefsIn]) async {
  try {
    final prefs = prefsIn ?? await SharedPreferences.getInstance();
    final config = await StorageService.loadThemePreferences(prefs);
    AppTheme.setMode(config.themeMode, refreshOverlay: false);
    // v1.8.0：恢复自定义主题色（0 = 未设置，保持默认墨黑）
    if (config.primaryColor != 0) {
      AppTheme.setPrimary(Color(config.primaryColor));
    }
    // v1.5.0：恢复页面背景色（2026-11-03 起浅色/深色各存一份）
    final bg = await StorageService.loadUiBackgroundColor(prefs);
    if (bg != null) AppTheme.setBackground(bg, refreshOverlay: false);
    final bgDark = await StorageService.loadUiBackgroundColorDark(prefs);
    if (bgDark != null) {
      AppTheme.setBackgroundDark(bgDark, refreshOverlay: false);
    }
    // 2026-11-04（实验性）：手绘纸纹背景。只存一个稳定 id（默认 none），
    // 读失败 / 遇到未知 id 都回落 none —— 绝不能让一个坏字符串挡住启动。
    await restoreHandDrawnBackground(prefs);
    // 界面风格和 Native 材质
    AppTheme.setNativeFinish(
      NativeFinish.fromId(await StorageService.loadNativeFinish(prefs)),
      refreshOverlay: false,
    );
    AppTheme.setDesignStyle(
      AppDesignStyle.fromId(await StorageService.loadDesignStyle(prefs)),
      refreshOverlay: false,
    );
    // 全局圆角：启动时必须 apply 一次，否则设置页滑杆的值存了、重启却回到默认。
    AppTheme.setRadiusScale(await StorageService.loadUiRadiusScale(prefs));
    // 字体缩放 / 动画时长：启动时读出并 apply（否则设置里改了、重启就丢）。
    UiPrefs.setTextScale(await StorageService.loadUiTextScale(prefs));
    UiPrefs.setMotion(await StorageService.loadUiMotion(prefs));
    // 振动强度兼容旧开关、四档与当前五档。
    UiPrefs.setHapticLevel(await StorageService.loadUiHapticLevel(prefs));
    // 字体族：2026-11-03 新增「通用设置 · 字体设置」，同样要启动恢复。
    UiPrefs.setFontFamily(await StorageService.loadUiFontFamily(prefs));
    await AppLocale.ensureLoaded(prefs);
  } catch (e) {
    // 外观恢复失败绝不能挡住启动，退回默认值即可。
    debugPrint('[main] 外观恢复失败，使用默认外观: $e');
  }
}

class XiYuanToolboxApp extends StatefulWidget {
  const XiYuanToolboxApp({super.key});

  @override
  State<XiYuanToolboxApp> createState() => _XiYuanToolboxAppState();
}

class _XiYuanToolboxAppState extends State<XiYuanToolboxApp>
    with WidgetsBindingObserver {
  Timer? _sessionTimer;

  // 合并所有根级外观/排版/语言通知到单一 Listenable，消除 radiusNotifier 双重监听与
  // 5 层嵌套 ValueListenableBuilder；仅监听 UiPrefs.typographyNotifier，修改振动/动效不重建整树。
  static final Listenable _rootListenable = Listenable.merge(<Listenable>[
    AppTheme.appearance,
    AppTheme.modeNotifier,
    AppTheme.radiusNotifier,
    AppTheme.backgroundNotifier,
    AppTheme.backgroundDarkNotifier,
    AppTheme.primaryNotifier,
    UiPrefs.typographyNotifier,
    AppLocale.notifier,
  ]);

  void _watchSession() {
    _sessionTimer ??= Timer.periodic(const Duration(minutes: 1), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(ControlService.maintainSession());
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _watchSession();
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // v2.2.13：从后台回到前台时刷新桌面小组件（跨天/课程变更场景）
    if (state == AppLifecycleState.resumed) {
      WidgetSyncService.syncTodayCourses(skipIfUnchanged: true);
      unawaited(ControlService.warmUp());
      // 本地提醒重排（带指纹与冷却保护，常规切回前台零开销）。
      unawaited(_rescheduleAllReminders());
    }
  }

  /// 重排所有本地提醒（待办 + 上课）。
  ///
  /// 失败静默：重排只是兜底，不该因为它影响 App 启动或切前台。
  Future<void> _rescheduleAllReminders() async {
    try {
      await TodoRepository.instance.rescheduleAll(force: false);
      await CourseReminderService.rescheduleAll(force: false);
    } catch (e) {
      debugPrint('回前台重排提醒失败: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return InkDropThemeFlipHost(
      child: ListenableBuilder(
        listenable: _rootListenable,
        builder: (context, _) => MaterialApp(
          title: '掌上锡院',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: AppTheme.currentMode,
          navigatorObservers: [routeObserver],
          // 系统组件（日期/时间选择器、文本选择菜单、对话框按钮）也跟着语言走。
          locale: AppLocale.current == AppLanguage.en
              ? const Locale('en')
              : const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          // 全局字体缩放 + 指针层轻触反馈。
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(
                ((MediaQuery.textScalerOf(context).scale(14) / 14) *
                        UiPrefs.textScale)
                    .clamp(0.8, 2.5),
              ),
            ),
            child: TapHapticsScope(child: child!),
          ),
          home: const MainApp(),
        ),
      ),
    );
  }
}
