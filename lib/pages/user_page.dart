import 'onboarding_page.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' show ClientException;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/app_locale.dart';
import '../services/storage_service.dart';
import '../services/nav_prefs.dart';
import '../services/dorm_service.dart';
import '../services/campus/cas_diagnostics.dart';
import '../services/campus/cas_session_center.dart';
import '../services/campus/cprint_client.dart';
import '../services/campus/cprint_scan_storage.dart';
import '../services/api_service.dart';
import '../services/control_service.dart';
import '../services/course_sync_service.dart';
import '../theme/app_theme.dart';
import 'dorm_dialog.dart';
import 'user/user_cards.dart';
import 'settings_page.dart';
import 'widget_hub_page.dart';
import '../services/data_wipe.dart';
import '../widgets/coach_tip.dart';
import '../services/current_tab.dart';
import '../services/auth_gate.dart';
import 'invite/invite_page.dart';
import '../app.dart';
import '../services/login_prefetch_service.dart';
import '../services/login_sync_progress.dart';
import '../widgets/login_sync_dialog.dart';
import '../services/widget_sync_service.dart';
import '../providers/course_provider.dart';
import '../providers/grade_provider.dart';
import '../providers/user_config_provider.dart';
import '../services/campus/campus_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../widgets/app_card.dart';
import '../widgets/style_chrome.dart';

/// 「我的」页。
///
/// 两种形态（**纯本地、无云端账号**）：
///   · 未登录 → 直接就是**登录页**（统一身份认证：学号 + 密码）
///   · 已登录 → 个人信息页（顶部「掌上锡院」+ 一卡通余额 + 姓名/学号）
///
/// 「登录」= 拿学号密码走一次 CAS，校验通过后**存到本机**；没有注册、没有令牌、
/// 不连任何服务器。换账号请先在设置里退出登录。
class UserPage extends StatefulWidget {
  const UserPage({super.key});

  @override
  State<UserPage> createState() => _UserPageState();
}

class _UserPageState extends State<UserPage> with WidgetsBindingObserver {
  UserConfig _config = const UserConfig();
  final _usernameCtl = TextEditingController();
  final _passwordCtl = TextEditingController();

  /// 首次从本机读配置（读完才知道该显示登录页还是信息页）
  bool _loading = true;

  bool _loggingIn = false;
  bool _rememberWebPassword = true;
  String? _loginError;
  bool _obscurePassword = true;

  /// 登录页顶部那张「友情提醒」是否已关掉。
  bool _loginTipHidden = false;
  // 引导气泡要悬在「统一认证那一行」正上方，位置只能量出来：
  // `_tipBottom` 是气泡下沿到 Stack 底部的距离，`_tipArrowInset` 让箭头水平对准那一行。
  double? _tipBottom;
  double _tipArrowInset = 60;
  final GlobalKey _loginStackKey = GlobalKey();
  final GlobalKey _loginLinkKey = GlobalKey();

  /// 学生姓名（来自教务成绩查询的学生信息；拿不到时为空）
  String _studentName = '';

  /// 宿舍（未填写 = null）。用户页与电费卡片共用这份存储。
  DormInfo? _dorm;

  /// 桌面小组件是否已添加到主屏（null = 尚未查询出来）。仅用于入口右侧的一行状态字。
  bool? _widgetInstalled;
  bool? _examWidgetInstalled;
  bool? _cardWidgetInstalled;

  /// 应用版本号 —— **运行时从编译产物读取**（见 `_load()`），不手写副本。
  /// 真相源只有 `pubspec.yaml` 的 `version:`，Android 侧由 flutter.versionName 自动取。
  String _appVersion = '';

  /// 项目主页（登录页展示、点击在浏览器打开）。
  static const String _repoUrl = 'https://github.com/douge0906/xiyuan_pocket';

  /// 「登录后引导填宿舍」只问一次。
  ///
  /// 为什么要这个标记：电费要靠宿舍号（楼栋 + 房号）才有意义，而新人登录后
  /// 根本没绑过宿舍 —— 首页电费卡永远「未设置」。用户要求「电费自动同步，
  /// 此步骤触发宿舍号填写」，那就必须在登录链路里主动问一次；但**不能每次
  /// 登录都问**，否则换账号 / 重登录会被同一个弹窗反复打断。
  /// 点了「以后再说」也算问过（用户已经知道这件事在哪改）。
  static const String _kDormAsked = 'dorm_asked_after_login_v1';

  /// 「用户进入本页」的监听注销函数（首页齿轮请求打开设置时用）。
  void Function()? _unsubEntered;

  // ---------------- 教程锚点 ----------------
  final GlobalKey _kHeader = GlobalKey();
  final GlobalKey _kBind = GlobalKey();

  /// 是否已登录 = 本机是否存了统一认证账号
  bool get _loggedIn => _config.username.trim().isNotEmpty;

  // ---------------- 极简模式 / 登录失败 ----------------

  /// 极简模式 = 导航预设为「极简」（只留课表 + 我的）。
  ///
  /// 以预设为准而不是“猜隐藏项”：用户手动藏掉三页时属于自定义，
  /// 不该被当成极简，否则关掉开关会覆盖他自己的布局。
  bool get _minimalMode => NavPrefs.preset == NavPreset.minimal;

  Future<void> _setMinimalMode(bool value) async {
    if (value) {
      await NavPrefs.applyPreset(NavPreset.minimal);
    } else {
      await NavPrefs.leaveMinimal();
    }
    if (mounted) setState(() {});
  }

  void _onNavPrefsChanged() {
    if (mounted) setState(() {});
  }

  /// 连续登录失败次数（跨启动保留）。
  int _loginFails = 0;
  static const String _kLoginFails = 'login_fail_count_v1';

  Future<void> _saveLoginFails(int value) async {
    _loginFails = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kLoginFails, value);
    } catch (_) {
      // 记不住就算了，不影响登录
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 第 3 条：给第一次登录的人看一次；关过就不再显示。
    unawaited(StorageService.loadGuideSeen('login_tip').then((seen) {
      if (mounted && seen) setState(() => _loginTipHidden = true);
    }));
    // 设置页改了导航（隐藏/排序）→ 本页开关状态跟着变
    NavPrefs.notifier.addListener(_onNavPrefsChanged);
    // 首页齿轮请求「打开设置」时，由本页接收并打开（2026-11-03）。
    _unsubEntered = CurrentTab.addListener((page) {
      if (page == NavPageRef.user) {
        _consumePendingSettings();
        _consumePendingInvite();
      }
    });
    _load();
  }

  /// 首页齿轮点了「打开设置」→ 本页被切到前台时消费这个信号（2026-11-03）。
  ///
  /// 为什么由「我的」页接：`SettingsPage` 要的 `onLogout` / `onThemeChanged` /
  /// `onPrimaryChanged` 全是本页的私有方法，首页造不出来。
  ///
  /// 用 [CurrentTab] 而不是在 initState 里判 —— 首次预热时本页会被建出来，
  /// 但用户还没真正切过来；只有在 `notifyEntered(NavPageRef.user)` 之后
  /// 打开设置才符合「点了齿轮就该看到设置」。
  void _consumePendingSettings() {
    if (_loading || !AppTabs.pendingOpenSettings) return;
    if (CurrentTab.current != NavPageRef.user) return;
    AppTabs.pendingOpenSettings = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _openSettings();
    });
  }

  /// 邀请深链（`xiyuan://invite?c=...`）→ 切到「我的」页后直接打开邀请页。
  /// 邀请页 initState 会读取 `invite_pending_code` 并把码填进输入框。
  void _consumePendingInvite() {
    if (!AppTabs.pendingOpenInvite) return;
    if (CurrentTab.current != NavPageRef.user) return;
    AppTabs.pendingOpenInvite = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _openInvite(context);
    });
  }

  @override
  void didChangeMetrics() {
    // 键盘弹起会把链接顶上去，气泡要跟着走，否则箭头指空。
    if (_loginTipHidden || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measureLoginTip();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshWidgetStatus();
    }
  }

  Future<void> _refreshWidgetStatus() async {
    if (kIsWeb) return;
    final kinds = await WidgetSyncService.installedComponents();
    if (!mounted) return;
    setState(() {
      _widgetInstalled = kinds.contains(WidgetComponent.schedule);
      _examWidgetInstalled = kinds.contains(WidgetComponent.exam);
      _cardWidgetInstalled = kinds.contains(WidgetComponent.card);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NavPrefs.notifier.removeListener(_onNavPrefsChanged);
    _unsubEntered?.call();
    _usernameCtl.dispose();
    _passwordCtl.dispose();
    super.dispose();
  }

  /// 预取电费步骤使用的宿舍选择回调：先弹窗等用户填完，保存后把宿舍交回
  /// 预取服务，再继续电费抓取；取消则返回 null，服务层记为未绑定宿舍。
  Future<DormInfo?> _requireDormForPrefetch() async {
    if (!mounted) return null;
    final d = await showDormDialog(context);
    if (!mounted) return null;
    // 预取流程里用户取消（d == null）不等于「以后不再问」：不要写
    // dorm_asked，否则登录后本该补问的一次也被这条标记吞掉。
    if (d == null) return null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kDormAsked, true);
    await DormStore.save(d);
    if (!mounted) return null;
    setState(() => _dorm = d);
    return d;
  }

  /// 登录后问一次宿舍号（只问一次，见 [_kDormAsked]）。
  ///
  /// 链路：登录 → 预取（含电费）→ 本方法。到达这里时：
  /// · 宿舍已绑定 → 什么都不做（预取那一步已经把余额抓回来了）；
  /// · 宿舍未绑定且没问过 → 直接弹 [showDormDialog]；
  /// · 填了就顺手查一次电费写缓存，首页电费卡立刻有数；
  /// · 用户点「以后再说」/ 直接关掉 → 也记成「问过」，不再打扰。
  Future<void> _askDormAfterLogin() async {
    if (!mounted) return;
    if (_dorm != null) return;
    final prefs = await SharedPreferences.getInstance();
    if ((prefs.getBool(_kDormAsked) ?? false)) return;
    if (!mounted) return;

    final d = await showDormDialog(context);
    if (!mounted) return;
    await prefs.setBool(_kDormAsked, true);
    if (d == null) return; // 「以后再说」：不追问，入口一直在「我的」页

    await DormStore.save(d);
    if (!mounted) return;
    setState(() => _dorm = d);

    // 顺手查一次，首页电费卡不用等用户再去点一次
    try {
      final info = await DormService.query(d);
      if (info != null) {
        await DormService.saveElecCache(info, d);
        if (info.balance != null) {
          await DormService.saveElecPoint(info.balance!,
              kwh: info.kwh, dorm: d);
        }
        if (!mounted) return;
        _snack(
          info.balance == null
              ? S.trArgs('已记录 {name}', {'name': d.display})
              : S.trArgs('{name} 电费余额 ¥{amount}', {
                  'name': d.display,
                  'amount': info.balance!.toStringAsFixed(2),
                }),
        );
      } else {
        // 查不到也把原因说出来：节流 / 楼栋不在预置表 / 票据失败，这三种
        // 用户该做的事完全不同（等几秒 / 换楼栋 / 重新登录），一句
        // 「余额稍后自动获取」让人除了干等没有别的选择。
        final reason = DormService.lastLoginError.trim();
        _snack(reason.isEmpty
            ? S.trArgs('已记录 {name}（余额稍后自动获取）', {'name': d.display})
            : S.trArgs('已记录 {name}，电费：{reason}',
                {'name': d.display, 'reason': reason}));
      }
    } catch (err) {
      final reason = DormService.lastLoginError.trim();
      _snack(reason.isEmpty
          ? S.trArgs('已记录 {name}', {'name': d.display})
          : S.trArgs(
              '已记录 {name}，电费：{reason}', {'name': d.display, 'reason': reason}));
    }
  }

  /// 轻提示（本页多处用到）。
  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: const Duration(milliseconds: 1800),
        ),
      );
  }

  /// 编辑宿舍：居中弹窗（楼栋可搜索 + 房号），保存后刷新本页。
  Future<void> _editDorm() async {
    final d = await showDormDialog(context, current: _dorm);
    if (d == null || !mounted) return;
    await DormStore.save(d);
    if (!mounted) return;
    setState(() => _dorm = d);
    // 轻提示：宿舍一改，首页电费会跟着换房间，给个明确回执
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(S.trArgs('已切换到 {name}', {'name': d.display})),
          duration: const Duration(milliseconds: 1600),
        ),
      );
  }

  Future<void> _openInvite(BuildContext context) async {
    final ok = await AuthGate.ensureLoggedIn(context);
    if (!ok || !context.mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const InvitePage()),
    );
  }

  Future<void> _load() async {
    final config = await StorageService.loadUserConfig();
    final name = await StorageService.loadStudentName();
    final widgetKinds = kIsWeb
        ? const <WidgetComponent>{}
        : await WidgetSyncService.installedComponents();
    final widgetInstalled = widgetKinds.contains(WidgetComponent.schedule);
    final examWidgetInstalled = widgetKinds.contains(WidgetComponent.exam);
    final cardWidgetInstalled = widgetKinds.contains(WidgetComponent.card);
    final dorm = await DormStore.load();
    // 版本号从 APK 里读（值由 pubspec.yaml 的 version 编译进来），不手写
    final info = await PackageInfo.fromPlatform();
    int fails = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      fails = prefs.getInt(_kLoginFails) ?? 0;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _loginFails = fails;
      _appVersion = info.version;
      _config = config;
      _usernameCtl.text = config.username;
      _passwordCtl.text = config.password;
      _rememberWebPassword = config.rememberPassword;
      _studentName = name;
      _widgetInstalled = widgetInstalled;
      _examWidgetInstalled = examWidgetInstalled;
      _cardWidgetInstalled = cardWidgetInstalled;
      _dorm = dorm;
      _loading = false;
    });
    _consumePendingSettings();
    if (config.username.trim().isNotEmpty) {
      _ensureStudentName();
    }
  }

  /// 连续 3 次失败：给出可执行的出路（浏览器登录 / 连接诊断 / 等待解锁）。
  Future<void> _showLoginHelp() async {
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('连续 3 次登录失败',
            style: TextStyle(fontSize: AppTheme.fontTitle)),
        content: const Text(
          '可能是密码错误、验证码识别失败，或账号已被临时锁定。\n'
          '建议先用浏览器打开统一认证页面确认能否登录；'
          '如果那边也提示错误，请等 10-15 分钟再试。',
          style: TextStyle(fontSize: AppTheme.fontSmall, height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('later'),
            child: Text(S.tr('稍后再试')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('diag'),
            child: Text(S.tr('连接诊断')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('browser'),
            child: Text(S.tr('打开统一认证页面')),
          ),
        ],
      ),
    );
    if (action == 'browser') {
      await launchUrl(
        Uri.parse('https://wxcas.cwxu.edu.cn/lyuapServer/login'),
        mode: LaunchMode.externalApplication,
      );
    } else if (action == 'diag') {
      await _showDiagnostics();
    }
  }

  /// 诊断「App 连不上、浏览器却正常」到底卡在哪一步。
  Future<void> _showDiagnostics() async {
    final probes = await CasDiagnostics.run();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.tr('连接诊断'),
            style: const TextStyle(fontSize: AppTheme.fontTitle)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final p in probes)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      p.ok ? Icons.check_circle_outline : Icons.error_outline,
                      size: 16,
                      color: p.ok ? AppTheme.success : AppTheme.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('${p.label}：${p.detail}',
                          style: const TextStyle(
                              fontSize: AppTheme.fontSmall, height: 1.5)),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Text(
              S.tr('登录页通、验证码接口不通 → 多半是学校对接口做了限制；\n两者都不通 → 网络或校园网限制。'),
              style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  height: 1.6,
                  color: context.textTertiary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(S.tr('知道了')),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 登录

  /// 登录：CAS 校验账密 → 校验通过才落盘到本机。
  Future<void> _login() async {
    if (_loggingIn) return;
    final u = _usernameCtl.text.trim();
    final p = _passwordCtl.text;
    if (u.isEmpty || p.isEmpty) {
      setState(() => _loginError = S.tr('请填写学号与密码'));
      return;
    }

    setState(() {
      _loggingIn = true;
      _loginError = null;
    });

    try {
      // ① 走一次真实 CAS 登录 —— 账密不对这里就抛错，不会把错误账密存下来。
      //    Web 走服务端代理两步登录（验证码人工回填）；原生走一步 CAS 直连。
      final authenticated = await _authenticate(u, p);
      if (!mounted) return;
      if (!authenticated) {
        setState(() => _loggingIn = false);
        return;
      }

      // ② 落盘（唯一真相源 = StorageService；同时通知其它页刷新）
      // container 不依赖下面的 await 结果，先取出来，避免 await 之后再碰 context
      final container = ProviderScope.containerOf(context, listen: false);
      final base = await StorageService.loadUserConfig();
      final cfg = base.copyWith(
        username: u,
        password: p,
        rememberPassword: kIsWeb ? _rememberWebPassword : base.rememberPassword,
      );
      await container.read(userConfigProvider.notifier).update(cfg);
      container.invalidate(gradeProvider);
      if (!mounted) return;

      setState(() {
        _config = cfg;
        _loggingIn = false;
      });

      // ③ 后台静默补数据（能获取就获取，拿不到就算），不阻塞登录动画
      _ensureStudentName();
      // ④ 登录成功 = 顺手把课表同步一次（已取消课表页的「教务导入」按钮，
      //     这一步接管了它）。静默：登录动画不该因为教务慢而卡住；
      //     同步失败也不会动已有课表，用户随时能用课表页的刷新键手动重来。
      // 登录成功 → 失败计数清零
      if (_loginFails != 0) await _saveLoginFails(0);
      // 控制台：设备登记 + 断言登录（失败静默，不影响本机功能）
      unawaited(ControlService.warmUp(force: true));
      // ⑤ 弹「自动同步」进度条，再把每一步推到它上面。
      //
      // 为什么要弹：首次登录会一次性触发课表 / 成绩 / 考试 / 教材 / 一卡通
      // 五件事，以前全静默跑，用户看到的是「点完登录，愣了几秒，课表突然
      // 换了」——像是 App 自己动了。现在一行一件事，跑完自己关。
      //
      // 课表同步与其余预取共用同一个教务会话（含 csrftoken），必须串行：
      // 先课表，完成后再拉成绩 / 考试 / 教材，避免并发互相顶掉会话。
      // 进度条不阻塞登录：`show` 只等对话框关，同步在后台继续，用户点
      // 「后台继续」也不会中断。
      if (!mounted) return; // 上面有 await，用 context 前必须再确认一次
      unawaited(LoginSyncDialog.show(context));
      LoginSyncProgress.running(LoginSyncStep.courses);
      unawaited(
        CourseSyncService.sync(container).then((r) {
          LoginSyncProgress.mark(
            LoginSyncStep.courses,
            r.ok ? LoginSyncStatus.done : LoginSyncStatus.failed,
            note: r.ok ? S.trArgs('{n} 门课', {'n': r.totalCourses}) : r.message,
          );
          // 课表同步会顺手把姓名写进缓存（含新生），这里立刻读回来显示，
          // 否则要等下次冷启动 _load() 才看得到。
          if (r.ok) unawaited(_reloadStudentName());
        }).catchError((Object e) {
          LoginSyncProgress.failed(LoginSyncStep.courses, note: S.tr('网络异常'));
        }).whenComplete(
          () => LoginPrefetchService.run(
            container,
            onRequireDorm: _requireDormForPrefetch,
          ).then((_) {
            // 预取跑完（含「电费」那步）再问宿舍号：此时若宿舍已绑定，
            // 预取里已经把余额写进缓存，不需要再问。
            if (mounted && !kIsWeb) _askDormAfterLogin();
          }),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final offline = kIsWeb && (e is ClientException || e is TimeoutException);
      final message = offline ? '连接失败，请检查网络后重试'
          : e.toString().replaceFirst('Exception: ', '').trim();
      setState(() {
        _loggingIn = false;
        _loginError = message;
      });
      if (offline) return;
      await _saveLoginFails(_loginFails + 1);
      if (_loginFails >= 3 && mounted) await _showLoginHelp();
    }
  }

  /// 登录校验：原生一步 CAS 直连；Web 走服务端代理（服务端自动识别验证码，
  /// 识别成功就直接登录成功，只有三轮都失败才弹人工回填）。
  Future<bool> _authenticate(String u, String p) async {
    if (!kIsWeb) {
      await ApiService.verifyLogin(u, p);
      return true;
    }
    final start = await ApiService.beginWebLogin(u, p);
    if (start.loggedIn) return true;
    try {
      if (!mounted) return false;
      final code = await _showCaptchaDialog(start.captchaB64);
      if (!mounted || code == null || code.trim().isEmpty) return false;
      await ApiService.submitWebCaptcha(code);
      return true;
    } finally {
      LocalCampusService.cancelWebCaptcha();
    }
  }

  /// Web 验证码回填弹窗：展示代理取回的验证码图，用户识别后回填。
  ///
  /// 软键盘适配（2026-11-25 Web UX 审查 P0）：原来用 AlertDialog，
  /// 键盘弹起时在窄屏（手机上）验证码输入框会被键盘顶出可视区，用户
  /// 看不见自己输的内容。这里改成 **居中自定义弹窗**（R8：白底 / 1px 边框 /
  /// 20 圆角 / 右上角 ×），由 Dialog 避让键盘，并允许内容整体滚动。
  Future<String?> _showCaptchaDialog(String captchaB64) {
    final ctl = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        // 图片 base64 坏了就退化成「没有验证码图」，不让整个登录流程炸掉。
        Widget captchaImage = const SizedBox.shrink();
        if (captchaB64.isNotEmpty) {
          try {
            captchaImage = Image.memory(base64Decode(captchaB64), height: 64,
                errorBuilder: (_, __, ___) => const Center(
                    child: Text('验证码图片加载失败，请重新登录')));
          } catch (_) {
            captchaImage = const SizedBox(
              height: 64,
              child: Center(
                child: Text(
                  '验证码图片加载失败，请重新登录',
                  style: TextStyle(fontSize: AppTheme.fontSmall),
                ),
              ),
            );
          }
        }
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            side: BorderSide(color: context.borderColor),
          ),
          insetPadding: const EdgeInsets.symmetric(horizontal: 24),
          child: Padding(
            // Dialog 已扣除键盘高度，再扣一次会让小屏可用区域变成零。
            padding: const EdgeInsets.only(
              left: 20,
              right: 20,
              top: 16,
              bottom: 16,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '输入验证码',
                          style: TextStyle(fontSize: AppTheme.fontTitle),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: Icon(Icons.close_rounded,
                            size: 20, color: context.textTertiary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  captchaImage,
                  const SizedBox(height: 12),
                  TextField(
                    controller: ctl,
                    decoration: const InputDecoration(labelText: '验证码'),
                    textAlign: TextAlign.center,
                    autofocus: true,
                    autocorrect: false,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (code) {
                      if (code.trim().isNotEmpty) Navigator.of(ctx).pop(code.trim());
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('取消'),
                      ),
                      TextButton(
                        onPressed: () =>
                            Navigator.of(ctx).pop(ctl.text.trim()),
                        child: const Text('确定'),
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
  }

  /// 补学生姓名（**登录后静默进行，拿不到就算**）：来自教务成绩查询的学生信息。
  ///
  /// 拿不到就保持为空（界面显示「—」）—— 例如新生尚无成绩记录时，
  /// 正方教务的成绩行里没有学生信息。**不弹错、不阻塞**。
  Future<void> _ensureStudentName() async {
    if (!_loggedIn || _studentName.isNotEmpty) return;

    // 先看缓存：课表同步会把课表响应里的 `xsxx.XM` 落进 `student_name`
    // （见 CourseSyncService.sync），新生没有成绩记录也能拿到姓名。
    // 不先读这一步的话，新生这个方法是必空的 —— 成绩查询那条路对他们无效。
    try {
      final cached = await StorageService.loadStudentName();
      if (cached.isNotEmpty) {
        if (mounted) setState(() => _studentName = cached);
        return;
      }
    } catch (_) {
      // 读缓存失败不阻塞下面的成绩查询
    }

    try {
      final info = await ApiService.tryFetchStudentInfo();
      final name = (info?['xm'] ?? '').toString().trim();
      if (name.isEmpty) return;
      await StorageService.saveStudentName(name);
      if (mounted) setState(() => _studentName = name);
    } catch (_) {
      // 静默：姓名只是展示信息，拿不到不影响任何功能
    }
  }

  /// 登录成功、课表同步成功后，从缓存重读姓名并刷新。
  ///
  /// `_load()` 只在页面初始化时读一次缓存，而登录在它之后 —— 不补这一步，
  /// 新生要冷启动一次才看得到自己的名字。
  Future<void> _reloadStudentName() async {
    if (!mounted || _studentName.isNotEmpty) return;
    try {
      final name = await StorageService.loadStudentName();
      if (name.isNotEmpty && mounted) setState(() => _studentName = name);
    } catch (_) {
      // 静默
    }
  }

  // ------------------------------------------------------------ 页面动作

  /// 打开设置页（右上角齿轮 / 关于栏「设置」入口共用）。
  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsPage(
          onLogout: ({bool wipe = false}) => _logout(wipe: wipe),
          signedIn: _config.username.trim().isNotEmpty,
          themeMode: _config.themeMode,
          onThemeChanged: _toggleTheme,
          primaryColor: AppTheme.primaryNotifier,
          onPrimaryChanged: _setPrimaryColor,
        ),
      ),
    );
    // 设置页可能改过主题，回来刷新本页展示
    if (mounted) setState(() {});
  }

  /// 退出登录。
  ///
  /// [wipe] = false（默认）：只退出账号、清会话，本机课表/待办/成绩/已读和
  /// 外观设置都保留；[wipe] = true 才是「清除所有数据」的完整清空。
  ///
  /// 2026-12-08 拆开：以前「退出登录」也调 [DataWipe.wipeAll]，用户只想换个
  /// 账号，却连待办、课表和字号主题一起丢了，而且和设置页的「清除所有数据」
  /// 变成两个入口做同一件事。
  Future<void> _logout({bool wipe = false}) async {
    // 先撤销控制台会话，再清本地数据 —— 清空后就没有设备令牌可用了。
    await ControlService.logout();
    // 2026-10-13：退出时把内存里的教务会话也清掉 ——
    // 否则同进程内继续查询仍会复用上一个账号的会话（配合 DataWipe 清落盘部分）。
    LocalCampusService.clear();

    if (wipe) {
      // 全量清空本地数据（含待办、课表、成绩、已读、订阅、教程标记）
      await DataWipe.wipeAll();

      // 内存态 provider 一并重置 —— 否则界面仍显示旧数据（文件清了但内存没清）
      // UserPage 是普通 StatefulWidget，没有 ref，用 ProviderContainer 取容器。
      if (mounted) {
        final container = ProviderScope.containerOf(context, listen: false);
        container.invalidate(courseProvider);
        container.invalidate(gradeProvider);
        container.invalidate(userConfigProvider);
      }

      // 外观全部回默认（浅色 + 墨黑 + 默认背景 + 默认圆角/字号/动效/振动/字体/语言）。
      // 走 `resetAppearanceInMemory()` 而不是在这里逐个 set：与 DataWipe 共用一份，
      // 以后加新的外观项只改一处，不会再漏。
      resetAppearanceInMemory();
    } else {
      // 只清账号与会话；主题、字号、课表、待办都还在。
      try {
        DormService.clearToken();
      } catch (_) {}
      try {
        await CprintClient.clear();
      } catch (_) {}
      try {
        await CasSessionCenter.clear();
      } catch (_) {}
      try {
        await CprintScanStorage.clear();
      } catch (_) {}
      await StorageService.clearCredentials();
      if (mounted) {
        final container = ProviderScope.containerOf(context, listen: false);
        container.invalidate(gradeProvider);
        container.invalidate(userConfigProvider);
      }
    }

    if (!mounted) return;
    final config =
        wipe ? const UserConfig() : await StorageService.loadUserConfig();
    if (!mounted) return;
    _usernameCtl.clear();
    _passwordCtl.clear();
    _rememberWebPassword = true;
    setState(() {
      _config = config;
      _studentName = '';
      _loginError = null;
      _obscurePassword = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content:
            Text(wipe ? S.tr('已退出登录，本地数据已清空') : S.tr('已退出登录，本机课表、待办和成绩仍保留')),
      ),
    );
  }

  Future<void> _toggleTheme(ThemeMode mode) async {
    AppTheme.setMode(mode);
    final config = _config.copyWith(themeMode: mode);
    await StorageService.saveUserConfig(config);
    if (mounted) setState(() => _config = config);
  }

  Future<void> _setPrimaryColor(Color c) async {
    AppTheme.setPrimary(c);
    final config = _config.copyWith(primaryColor: c.toARGB32());
    await StorageService.saveUserConfig(config);
    if (mounted) setState(() => _config = config);
  }

  // ------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_loading) {
      return Scaffold(
        backgroundColor: context.scaffoldColor,
        // 别再返回空白页（手机上表现为「点了没反应」）：给一个转圈 + 一行小字，
        // 告诉用户正在拉取本机数据。
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(
                strokeWidth: 2,
                color: AppTheme.primaryColor,
              ),
              const SizedBox(height: AppTheme.gapMd),
              Text(
                '正在加载…',
                style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  color: context.textTertiary,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return _loggedIn ? _buildProfilePage(isDark) : _buildLoginPage(isDark);
  }

  // ------------------------------------------------------------ 登录页

  /// 登录页顶部的一次性「友情提醒」。
  ///
  /// 只给还没登录过的人看：登录成功后这个页面本身就不再出现；
  /// 确实用不上的人点右上角 × 永久关掉。
  /// 量出「统一认证那一行」在页面里的位置，好把引导气泡悬在它正上方。
  ///
  /// 为什么不用固定数值：登录表单在可滚动区域里，不同机型、键盘弹起/收起都会变；
  /// 写死一个 bottom 在某个屏幕上正好，在另一个屏幕上就指到别处了。
  void _measureLoginTip() {
    final stackCtx = _loginStackKey.currentContext;
    final linkCtx = _loginLinkKey.currentContext;
    if (stackCtx == null || linkCtx == null) return;
    final stack = stackCtx.findRenderObject() as RenderBox?;
    final link = linkCtx.findRenderObject() as RenderBox?;
    if (stack == null || !stack.hasSize) return;
    if (link == null || !link.hasSize) return;

    final origin = link.localToGlobal(Offset.zero, ancestor: stack);
    // 气泡底边离目标上方 12px；箭头 10px 见方，压住卡片下沿 5px。
    // 上界是为了键盘弹起、链接被顶到顶部时不至于把气泡顶出屏幕（卡片约 190 高）。
    final rawBottom = stack.size.height - origin.dy + 12;
    final maxBottom = stack.size.height - 210;
    final bottom = rawBottom.clamp(12.0, maxBottom < 12 ? 12.0 : maxBottom);
    final centerX = origin.dx + link.size.width / 2;
    // 气泡本身是 `right: 14` 贴右边摆的，所以箭头在**卡片内部**的偏移要再减 14；
    // 箭头 10px 宽，取中心再减 5。
    final inset = (stack.size.width - 14 - centerX - 5).clamp(12.0, 240.0);

    if (_tipBottom == null ||
        (bottom - _tipBottom!).abs() > 1 ||
        (inset - _tipArrowInset).abs() > 1) {
      setState(() {
        _tipBottom = bottom;
        _tipArrowInset = inset;
      });
    }
  }

  Future<void> _dismissLoginTip() async {
    await StorageService.saveGuideSeen('login_tip');
    if (!mounted) return;
    setState(() => _loginTipHidden = true);
  }

  Widget _buildLoginPage(bool isDark) {
    if (!_loginTipHidden) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _measureLoginTip();
      });
    }
    return Scaffold(
      backgroundColor: context.scaffoldColor,
      body: StyleAtmosphereBackdrop(
          child: SafeArea(
        child: Stack(
          key: _loginStackKey,
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 48),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  24, 0, 24, kIsWeb ? 24 + MediaQuery.viewInsetsOf(context).bottom : 0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 8),

                    // 顶部：名称 + 版本
                    Center(
                      child: Column(
                        children: [
                          Icon(Icons.code_rounded,
                              size: 34, color: context.textTertiary),
                          const SizedBox(height: 10),
                          Text(
                            S.tr('掌上锡院'),
                            style: TextStyle(
                              fontSize: AppTheme.fontBody,
                              color: context.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Ver: $_appVersion',
                            style: TextStyle(
                              fontSize: AppTheme.fontSmall,
                              color: context.textTertiary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          // 项目主页（点击在浏览器打开）
                          GestureDetector(
                            onTap: () => launchUrl(
                              Uri.parse(_repoUrl),
                              mode: LaunchMode.externalApplication,
                            ),
                            child: Text(
                              _repoUrl.replaceFirst('https://', ''),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: AppTheme.fontSmall,
                                color: context.textTertiary,
                                decoration: TextDecoration.underline,
                                decorationColor: context.borderColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 32),

                    // 标题
                    Center(
                      child: Text(
                        S.tr('统一身份认证'),
                        style: TextStyle(
                          fontSize: AppTheme.fontDisplay,
                          fontWeight: FontWeight.bold,
                          color: context.textPrimary,
                        ),
                      ),
                    ),

                    const SizedBox(height: 28),

                    _fieldLabel(S.tr('学号')),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _usernameCtl,
                      autofillHints: const [AutofillHints.username],
                      autocorrect: false,
                      enabled: !_loggingIn,
                      textInputAction: TextInputAction.next,
                      decoration: _inputDecoration(
                        isDark: isDark,
                        hint: S.tr('请输入学号'),
                        icon: Icons.person_outline_rounded,
                      ),
                    ),

                    const SizedBox(height: 16),

                    _fieldLabel(S.tr('密码')),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _passwordCtl,
                      autofillHints: const [AutofillHints.password],
                      autocorrect: false,
                      enabled: !_loggingIn,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _login(),
                      decoration: _inputDecoration(
                        isDark: isDark,
                        hint: S.tr('请输入密码'),
                        icon: Icons.lock_outline_rounded,
                        suffix: IconButton(
                          onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword),
                          tooltip:
                              _obscurePassword ? S.tr('显示密码') : S.tr('隐藏密码'),
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 20,
                            color: context.textTertiary,
                          ),
                        ),
                      ),
                    ),

                    if (kIsWeb)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text('在此浏览器记住密码'),
                        subtitle: const Text('默认保存在本机浏览器，共用设备请取消勾选。'),
                        value: _rememberWebPassword,
                        onChanged: _loggingIn ? null : (value) =>
                            setState(() => _rememberWebPassword = value ?? false),
                      ),
                    if (_loginError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _loginError!,
                        style: const TextStyle(
                            fontSize: AppTheme.fontSmall,
                            color: AppTheme.danger,
                            height: 1.5),
                      ),
                    ],

                    const SizedBox(height: 28),

                    SizedBox(
                      height: 50,
                      child: ElevatedButton(
                        onPressed: _loggingIn ? null : _login,
                        child: _loggingIn
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: context.tokens.ctaForeground),
                              )
                            : Text(
                                S.tr('登录'),
                                style: const TextStyle(
                                    fontSize: AppTheme.fontTitle,
                                    fontWeight: FontWeight.w600),
                              ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // v1.7.2：**替换**掉原来那句合规小字（“登录即表示已阅读并同意相关说明…
                    // 密码仅保存在本机，不发送给任何服务器。”）—— 用户当时的原话是
                    // 「统一认证登录页面下方小字修改 修改为 新生需要进行统一认证登录账户激活
                    // 点击跳转（…）直接这样就行」，即只留这一行可点击指引，不再有两行小字。
                    // v1.6.5：新生账户激活指引 + 同一跳转地址）
                    GestureDetector(
                      key: _loginLinkKey,
                      onTap: () => launchUrl(
                        Uri.parse('https://wxcas.cwxu.edu.cn/lyuapServer/login'
                            '?service=https://my.cwxu.edu.cn/shiro-cas'),
                        mode: LaunchMode.externalApplication,
                      ),
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          S.tr('新生需要进行统一认证登录账户激活 点击跳转'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: AppTheme.fontSmall,
                            height: 1.6,
                            color: context.actionColor,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 40),
                  ],
                ),
              ),
            ),
            Positioned(
                top: 0,
                right: 8,
                child: TextButton.icon(
                  key: const ValueKey('login-settings'),
                  onPressed: _openSettings,
                  style: TextButton.styleFrom(
                      foregroundColor: context.textPrimary),
                  icon: const Icon(Icons.settings_outlined),
                  label: Text(S.t('set_title')),
                )),
            if (!_loginTipHidden && _tipBottom != null)
              CoachTipOverlay(
                bottom: _tipBottom!,
                arrowDown: true,
                arrowRightInset: _tipArrowInset,
                title: S.tr('友情提醒'),
                message: S.tr('系统使用学校统一认证登录。忘记密码或账号还没激活，'
                    '点下面那行「新生需要进行统一认证登录账户激活」，'
                    '去统一认证页面处理完再回来登录。'),
                onDismissed: _dismissLoginTip,
              ),
          ],
        ),
      )),
    );
  }

  Widget _fieldLabel(String text) => Text(
        text,
        style: TextStyle(
          fontSize: AppTheme.fontBody,
          fontWeight: FontWeight.w500,
          color: context.textPrimary,
        ),
      );

  InputDecoration _inputDecoration({
    required bool isDark,
    required String hint,
    required IconData icon,
    Widget? suffix,
  }) =>
      InputDecoration(
        hintText: hint,
        hintStyle:
            TextStyle(fontSize: AppTheme.fontBody, color: context.textTertiary),
        prefixIcon: Icon(icon, size: 20, color: context.textTertiary),
        suffixIcon: suffix,
        filled: true,
        fillColor: context.cardColor,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          borderSide: BorderSide(color: context.borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          borderSide: BorderSide(color: context.actionColor, width: 1.5),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          borderSide: BorderSide(color: context.borderColor),
        ),
      );

  // ------------------------------------------------------------ 已登录页

  Widget _buildProfilePage(bool isDark) {
    return Scaffold(
      backgroundColor: context.scaffoldColor,
      body: StyleAtmosphereBackdrop(
        child: CustomScrollView(
          slivers: [
            // 顶部：居中加粗「掌上锡院」+ 右上角设置齿轮
            SliverToBoxAdapter(
              child: UserTitleHeader(
                key: _kHeader,
                onOpenSettings: _openSettings,
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 8),
                    _sectionTitle(S.tr('我的信息')),
                    UserInfoCard(
                      key: _kBind,
                      name: _studentName,
                      studentId: _config.username,
                      dormText: _dorm?.display ?? '',
                      onDormTap: _editDorm,
                    ),
                    // 2026-12-08：删掉「主题」入口。
                    // 它只是跳到设置页，而设置页本身就在下面，主题偏好
                    // 应该只有一个家。这一组现在只剩「极简模式」，分区名
                    // 也从「外观」改成「导航」。
                    _sectionTitle(S.tr('导航')),
                    _card(
                      patchIndex: 1,
                      child: Column(
                        children: [
                          InkWell(
                            onTap: () => _setMinimalMode(!_minimalMode),
                            child: _listTile(
                              icon: Icons.visibility_off_outlined,
                              title: S.tr('极简模式'),
                              trailing: Switch(
                                key: const ValueKey('minimal-mode'),
                                value: _minimalMode,
                                activeTrackColor: Colors.black,
                                activeColor: Colors.white,
                                inactiveThumbColor: Colors.black,
                                trackOutlineColor:
                                    WidgetStateProperty.resolveWith((states) =>
                                        states.contains(WidgetState.selected)
                                            ? (isDark
                                                ? Colors.white70
                                                : Colors.black)
                                            : context.textTertiary),
                                onChanged: _setMinimalMode,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (!kIsWeb) ...[
                      _sectionTitle(S.tr('桌面小组件')),
                      _card(
                        patchIndex: 2,
                        child: Builder(builder: (context) {
                          final added = (_widgetInstalled == true ? 1 : 0) +
                              (_examWidgetInstalled == true ? 1 : 0) +
                              (_cardWidgetInstalled == true ? 1 : 0);
                          // 2026-11-23：副标题按用户要求去掉 —— 右侧的
                          // 「已添加 / 未添加」胶囊已经把状态说清了，再加一行
                          // 小字只是把行高从 42 撑到 62，卡片显得空。
                          return _widgetEntry(
                            icon: Icons.widgets_rounded,
                            title: S.tr('桌面小组件'),
                            installed: added > 0,
                            compact: true,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const WidgetHubPage(),
                              ),
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 8),
                    ],
                    // 邀请同学入口放在桌面小组件入口下方：用户先看到小组件，
                    // 再看到邀请；符合「功能入口 → 拉新入口」的层级。
                    _card(
                      patchIndex: 3,
                      child: _widgetEntry(
                        icon: Icons.people_alt_rounded,
                        title: S.tr('邀请同学'),
                        // 2026-12-08：副标题「让更多人使用到掌上锡院吧！」已删 ——
                        // 用户明确要求这两行入口不要小字。额度规则仍只在
                        // invite_page 里说明，入口保持单行。
                        installed: null,
                        compact: true,
                        onTap: () => _openInvite(context),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _sectionTitle(S.tr('关于')),
                    _card(
                      patchIndex: 4,
                      child: Column(
                        children: [
                          // 2026-11-04（m18409 #8）：版本号**只显示版本号**。
                          // 原来整行可点「检查更新」并带一个刷新图标 —— 用户明确
                          // 要求去掉：更新检查在 App 里已有三处自动触发
                          // （启动、回前台、登录后），这一行不该再承担入口。
                          _listTile(
                            icon: Icons.info_outline_rounded,
                            title: S.tr('版本号'),
                            trailing: Text('v$_appVersion',
                                style: TextStyle(
                                    fontSize: AppTheme.fontSmall,
                                    color: context.textTertiary)),
                          ),

                          _divider(),
                          // 交流群号从首页头部搬来：它属于「关于」，
                          // 不该占着首屏最贵的位置。
                          _listTile(
                            icon: Icons.groups_rounded,
                            title: S.tr('QQ内测交流群'),
                            trailing: Text('853204403',
                                style: TextStyle(
                                    fontSize: AppTheme.fontSmall,
                                    color: context.textTertiary)),
                          ),
                          _divider(),
                          // 引导页只有第一次会自己弹。想再看一遍、或者演示给别人看，
                          // 从这里进去；不会重置任何设置。
                          InkWell(
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<bool>(
                                builder: (_) => const OnboardingPage(),
                              ),
                            ),
                            child: _listTile(
                              icon: Icons.auto_awesome_rounded,
                              title: S.tr('再看一遍快速开始'),
                              trailing: Icon(Icons.chevron_right,
                                  color: context.textTertiary),
                            ),
                          ),
                          _divider(),
                          InkWell(
                            onTap: _openSettings,
                            child: _listTile(
                              icon: Icons.settings_rounded,
                              title: S.tr('设置'),
                              trailing: Icon(Icons.chevron_right,
                                  color: context.textTertiary),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: MediaQuery.paddingOf(context).bottom + 24,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 页面小工具

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 6, top: 10),
        child: Text(
          text,
          style: TextStyle(
              fontSize: AppTheme.fontSmall,
              fontWeight: FontWeight.w600,
              // 用语义色而不是固定灰：深色模式下也能保证对比度。
              color: context.textSecondary),
        ),
      );

  /// 用户页卡片：描边定形，阴影给层次。
  ///
  /// **不加内边距** —— 行内的分割线要左右贯通到卡片边缘；左右留白由每行自己控制。
  /// 否则「一行文字的卡片」会凭空多出 32px 高，整页显得很空。
  /// [compact] 压缩上下留白：无副标题的单行入口（桌面小组件 / 邀请同学）
  /// 用默认的 13 上下留白会显得空旷 —— 一行正文只有 20 高，撑成 42+26=68
  /// 的卡片高度，四周全是空的。这两个入口传 true，其余调用点不受影响。
  Widget _widgetEntry({
    required IconData icon,
    required String title,
    String? subtitle,
    required bool? installed,
    required VoidCallback onTap,
    bool compact = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: Padding(
        padding:
            EdgeInsets.fromLTRB(14, compact ? 8 : 13, 10, compact ? 8 : 13),
        child: Row(
          children: [
            Container(
              width: compact ? 36 : 42,
              height: compact ? 36 : 42,
              decoration: BoxDecoration(
                color: context.actionColor.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
              child: Icon(icon,
                  size: compact ? 19 : 22, color: context.actionColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: AppTheme.fontBody,
                          fontWeight: FontWeight.w600,
                          color: context.textPrimary)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(subtitle,
                        style: TextStyle(
                            fontSize: AppTheme.fontSmall,
                            color: context.textTertiary)),
                  ],
                ],
              ),
            ),
            if (installed != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (installed ? AppTheme.success : context.textTertiary)
                      .withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                ),
                child: Text(
                  installed ? S.tr('已添加') : S.tr('未添加'),
                  style: TextStyle(
                    fontSize: AppTheme.fontCaption,
                    fontWeight: FontWeight.w600,
                    color: installed ? AppTheme.success : context.textTertiary,
                  ),
                ),
              ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, color: context.textTertiary),
          ],
        ),
      ),
    );
  }

  Widget _card({required Widget child, int patchIndex = 0}) => AppCard(
        clipBehavior: Clip.antiAlias,
        radius: AppTheme.radiusLg,
        patchIndex: patchIndex,
        child: child,
      );

  Widget _divider() => Divider(height: 1, color: context.borderColor);

  /// 列表行：**固定 52 高**（原来用 ListTile，高度随内容浮动 →
  /// 几个「框框」高度不一致）。与身份卡共用同一行高。
  Widget _listTile({
    required IconData icon,
    required String title,
    required Widget trailing,
  }) =>
      SizedBox(
        height: UserInfoCard.rowHeight,
        child: Padding(
          padding:
              const EdgeInsets.symmetric(horizontal: UserInfoCard.rowPadding),
          child: Row(
            children: [
              Icon(icon, size: 20, color: context.actionColor),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title,
                    style: TextStyle(
                        fontSize: AppTheme.fontBody,
                        color: Theme.of(context).textTheme.bodyLarge?.color)),
              ),
              trailing,
            ],
          ),
        ),
      );
}
