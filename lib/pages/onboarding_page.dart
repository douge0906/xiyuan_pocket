import 'dart:async';

import 'package:flutter/material.dart';
import '../widgets/deer_state.dart';

import '../services/app_locale.dart';
import '../services/campus_location.dart';
import '../services/haptics.dart';
import '../services/legal_consent.dart';
import '../services/nav_prefs.dart';
import '../services/notification_service.dart';
import '../services/onboarding_prefs.dart';
import '../services/ui_prefs.dart';
import '../services/storage_service.dart';
import '../widgets/design_style_picker.dart';
import '../widgets/style_chrome.dart';
import '../theme/app_theme.dart';
import 'legal_doc_page.dart';

/// 首次启动的「快速开始」。
///
/// 七步：欢迎 → 五个 Tab 是干什么的 → 默认 / 极简二选一 →
/// 界面风格 → 语言 → 可选权限 → 隐私同意并去登录。
///
/// 设计上刻意和 App 内一致：墨黑主色、白卡、1px 淡描边、20 圆角；
/// 每屏只做一件事，正文不超过一行 —— 首屏引导最怕小字堆成说明书。
/// 动效只用三样：出现（位移 + 淡入，错峰）、放大弹出、抖动（点错时）。
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const int _stepCount = 7;

  final PageController _pager = PageController();
  int _step = 0;
  OnboardingMode _mode = OnboardingMode.full;
  NavBarMode _navBarMode = NavPrefs.mode;
  AppLanguage _language = AppLocale.current;
  AppLanguage? _langSwitching;
  bool _agreed = false;
  bool _finishing = false;

  // 权限页的状态：只在用户主动点「允许通知」后才变化，
  // 没点过就不显示任何成败判断（避免一进来就假装未授权）。
  bool _notifAsked = false;
  bool _notifGranted = false;
  bool _notifBusy = false;
  bool _locationBusy = false;
  bool _locationAsked = false;
  String _location = 'denied';

  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  )..forward();

  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_checkLocation());
    // 已经给过通知权限的用户，开关直接显示为开。
    unawaited(NotificationService.notificationsEnabled().then((on) {
      if (!mounted || !on) return;
      setState(() {
        _notifGranted = true;
        _notifAsked = true;
      });
    }));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pager.dispose();
    _enter.dispose();
    _shake.dispose();
    super.dispose();
  }

  void _onPageChanged(int index) {
    setState(() => _step = index);
    _enter.forward(from: 0);
  }

  void _go(int index) {
    if (_finishing ||
        _langSwitching != null ||
        index < 0 ||
        index >= _stepCount) {
      return;
    }
    _pager.animateToPage(
      index,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  void _next() {
    if (_finishing) return;
    if (_step < _stepCount - 1) {
      _go(_step + 1);
      return;
    }
    if (!_agreed) {
      Haptics.tap();
      _shake.forward(from: 0);
      return;
    }
    unawaited(_finish());
  }

  Future<void> _finish() async {
    if (_finishing || _langSwitching != null) return;
    setState(() => _finishing = true);
    // 同意就落在这里 —— 原来那个启动弹窗把它合进了这一步。
    await LegalConsentService.accept();
    await OnboardingPrefs.markDone(_mode);
    // 极简模式 = 首页 / 消息 / 服务三页都隐藏，只留课表 + 我的。
    // 走预设而不是直接改隐藏项：预设会记录当前模式，之后在设置里
    // 关掉极简时才能正确恢复，而不是硬写回默认四页。
    await NavPrefs.applyPreset(
        _mode == OnboardingMode.minimal ? NavPreset.minimal : NavPreset.full);
    await NavPrefs.setMode(_navBarMode);
    if (!mounted) return;
    // 收尾：让「同意并去登录」有一个落地的瞬间，而不是一点就黑屏切走。
    final overlay = Overlay.of(context);
    final entry = OverlayEntry(builder: (_) => const _DoneFlash());
    overlay.insert(entry);
    await Future<void>.delayed(const Duration(milliseconds: 1250));
    entry.remove();
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  void _skip() {
    if (_finishing) return;
    // 只跳过介绍，不跳过模式选择：它决定底部导航的初始布局。
    // 已经在模式页时再点跳过，才直接去同意那一步。
    _go(_step < 2 ? 2 : _stepCount - 1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.scaffoldColor,
      body: StyleAtmosphereBackdrop(
        enabled: _step == 3,
        child: SafeArea(
          child: Column(
            children: [
              _buildTopBar(context),
              Expanded(
                child: PageView(
                  controller: _pager,
                  physics: const NeverScrollableScrollPhysics(),
                  onPageChanged: _onPageChanged,
                  children: [
                    _buildWelcome(context),
                    _buildTabs(context),
                    _buildMode(context),
                    _buildStyle(context),
                    _buildLanguage(context),
                    _buildPermission(context),
                    _buildConsent(context),
                  ],
                ),
              ),
              _buildBottom(context),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- 顶栏

  Widget _buildTopBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 10, 16, 0),
      child: Row(
        children: [
          // 进度：走到第几步，比「1/4」更安静。
          for (int i = 0; i < _stepCount; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              margin: const EdgeInsets.only(right: 6),
              width: i == _step ? 20 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: i <= _step ? context.actionColor : context.borderColor,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          const Spacer(),
          if (_step < _stepCount - 1)
            TextButton(
              onPressed: _skip,
              style: TextButton.styleFrom(
                foregroundColor: context.textTertiary,
                textStyle: TextStyle(
                  fontFamily:
                      Theme.of(context).textTheme.labelLarge?.fontFamily,
                  fontSize: AppTheme.fontSmall,
                  fontWeight: FontWeight.w500,
                ),
              ),
              child: Text(S.tr('跳过')),
            )
          else
            const SizedBox(height: 34),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 第一步

  Widget _buildWelcome(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: _Reveal(
              animation: _enter,
              from: 0.00,
              to: 0.50,
              offset: const Offset(0, 22),
              scaleFrom: 0.86,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // 一层很淡的柔光，让墨黑方块浮起来 —— 只用渐变，不加动画，
                  // 免得和标志本身的浮动撞在一起变成「两个东西在动」。
                  Container(
                    width: 178,
                    height: 178,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          context.actionColor.withValues(alpha: 0.10),
                          context.actionColor.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                  _AppIconMark(),
                ],
              ),
            ),
          ),
          const SizedBox(height: 26),
          Center(
            child: _Typewriter(
              text: S.tr('欢迎使用掌上锡院'),
              style: TextStyle(
                fontSize: AppTheme.fontHero - 3,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
                color: context.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: _Reveal(
              animation: _enter,
              from: 0.40,
              to: 0.85,
              offset: const Offset(0, 10),
              child: Text(
                S.tr('课表、消息、服务，一处搞定'),
                style: TextStyle(
                  fontSize: AppTheme.fontBody,
                  color: context.textSecondary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 32),
          _featureRow(
            context,
            index: 0,
            icon: Icons.calendar_month_rounded,
            title: S.tr('课程表'),
            desc: S.tr('今天上什么，一眼看到'),
          ),
          _featureRow(
            context,
            index: 1,
            icon: Icons.inbox_rounded,
            title: S.tr('消息'),
            desc: S.tr('教务通知、校园要闻，不用一个个翻网站'),
          ),
          _featureRow(
            context,
            index: 2,
            icon: Icons.apps_rounded,
            title: S.tr('服务'),
            desc: S.tr('成绩、空教室、云打印、校车'),
          ),
        ],
      ),
    );
  }

  Widget _featureRow(
    BuildContext context, {
    required int index,
    required IconData icon,
    required String title,
    required String desc,
  }) {
    return _Reveal(
      animation: _enter,
      from: 0.35 + index * 0.12,
      to: 0.85 + index * 0.05,
      offset: const Offset(0, 16),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: context.actionColor.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
              child: Icon(icon, size: 20, color: context.actionColor),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: AppTheme.fontTitle,
                      fontWeight: FontWeight.w600,
                      color: context.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    desc,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppTheme.fontSmall,
                      color: context.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- 第二步

  Widget _buildTabs(BuildContext context) {
    return _TabsStep(animation: _enter);
  }

  // ---------------------------------------------------------------- 第三步

  Widget _buildMode(BuildContext context) {
    final previewIcons = _mode == OnboardingMode.minimal
        ? const [
            Icons.calendar_month_rounded,
            Icons.person_rounded,
          ]
        : const [
            Icons.home_rounded,
            Icons.inbox_rounded,
            Icons.calendar_month_rounded,
            Icons.apps_rounded,
            Icons.person_rounded,
          ];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Reveal(
            animation: _enter,
            from: 0.00,
            to: 0.45,
            child: Text(
              S.tr('你习惯哪种？'),
              style: TextStyle(
                fontSize: AppTheme.fontDisplay,
                fontWeight: FontWeight.w700,
                color: context.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 8),
          _Reveal(
            animation: _enter,
            from: 0.10,
            to: 0.55,
            child: Text(
              S.tr('以后在「我的 → 极简模式」或「设置 → 界面与显示」里随时能改'),
              style: TextStyle(
                fontSize: AppTheme.fontSmall,
                color: context.textTertiary,
              ),
            ),
          ),
          const SizedBox(height: 22),
          // 两张卡要一样高：stretch 必须套在 IntrinsicHeight 里，
          // 直接放在可滚动区域里会拿到无限高度约束（RenderFlex 断言）。
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _Reveal(
                    animation: _enter,
                    from: 0.12,
                    to: 0.65,
                    offset: const Offset(-34, 0),
                    child: _ModeCard(
                      title: S.tr('默认模式'),
                      desc: S.tr('五个入口都在 · 推荐'),
                      icons: const [
                        Icons.home_rounded,
                        Icons.inbox_rounded,
                        Icons.calendar_month_rounded,
                        Icons.apps_rounded,
                        Icons.person_rounded,
                      ],
                      selected: _mode == OnboardingMode.full,
                      onTap: () {
                        Haptics.tap();
                        setState(() => _mode = OnboardingMode.full);
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: _Reveal(
                    animation: _enter,
                    from: 0.24,
                    to: 0.77,
                    offset: const Offset(34, 0),
                    child: _ModeCard(
                      title: S.tr('极简模式'),
                      desc: S.tr('只留课表和我的'),
                      icons: const [
                        Icons.calendar_month_rounded,
                        Icons.person_rounded,
                      ],
                      selected: _mode == OnboardingMode.minimal,
                      onTap: () {
                        Haptics.tap();
                        setState(() => _mode = OnboardingMode.minimal);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          _Reveal(
            animation: _enter,
            from: 0.28,
            to: 0.75,
            child: Text(
              S.tr('导航栏形态'),
              style: TextStyle(
                fontSize: AppTheme.fontTitle,
                fontWeight: FontWeight.w600,
                color: context.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _Reveal(
                    animation: _enter,
                    from: 0.32,
                    to: 0.85,
                    offset: const Offset(-28, 0),
                    child: _NavBarModeCard(
                      key: const ValueKey<String>('onboarding-nav-bottom'),
                      mode: NavBarMode.bottomBar,
                      title: S.tr('底部导航栏'),
                      desc: S.tr('经典底栏 · 随风格变化'),
                      icons: previewIcons,
                      selected: _navBarMode == NavBarMode.bottomBar,
                      onTap: () {
                        Haptics.tap();
                        setState(() => _navBarMode = NavBarMode.bottomBar);
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: _Reveal(
                    animation: _enter,
                    from: 0.40,
                    to: 0.92,
                    offset: const Offset(28, 0),
                    child: _NavBarModeCard(
                      key: const ValueKey<String>('onboarding-nav-edge'),
                      mode: NavBarMode.edgeMagneticIsland,
                      title: S.tr('侧边磁吸灵动条'),
                      desc: S.tr('右缘滑切 · 不占底部'),
                      icons: previewIcons,
                      selected: _navBarMode == NavBarMode.edgeMagneticIsland,
                      onTap: () {
                        Haptics.tap();
                        setState(
                            () => _navBarMode = NavBarMode.edgeMagneticIsland);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 第四步

  /// 切换时即时预览，不更改导航模式。
  Widget _buildStyle(BuildContext context) {
    return LayoutBuilder(
      builder: (context, bounds) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            20, (bounds.maxHeight * .09).clamp(16.0, 72.0), 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(S.tr('选一种界面风格'),
                style: TextStyle(
                    fontSize: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w700,
                    color: context.textPrimary)),
            const SizedBox(height: 8),
            Text(S.tr('点选预览七套风格。Native 可选液态玻璃或液态铬，之后也能在「设置 → 界面与显示」切换。'),
                style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    color: context.textSecondary)),
            const SizedBox(height: 20),
            ValueListenableBuilder<AppDesignStyle>(
              valueListenable: AppTheme.styleNotifier,
              builder: (context, selected, _) => DesignStylePicker(
                selected: selected,
                onChanged: (style) async {
                  AppTheme.setDesignStyle(style);
                  await StorageService.saveDesignStyle(style.id);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- 第五步

  /// 语言：选中即生效（写进 AppLocale），但这一步不阻塞继续。
  Widget _buildLanguage(BuildContext context) {
    Widget option(AppLanguage lang, String desc, IconData icon) {
      final on = _language == lang;
      return _Reveal(
        animation: _enter,
        from: lang == AppLanguage.zh ? 0.12 : 0.24,
        to: lang == AppLanguage.zh ? 0.65 : 0.77,
        offset: Offset(lang == AppLanguage.zh ? -24 : 24, 0),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            onTap: () async {
              if (lang == _language || _langSwitching != null) return;
              Haptics.tap();
              // 2026-12-09 用户更正：立即切换、留在本页预览，点「下一步」才翻页；
              // 切换时的加载动画保留，但只是短暂遮罩，不再自动翻页。
              setState(() {
                _language = lang;
                _langSwitching = lang;
              });
              try {
                await Future.wait([
                  AppLocale.setLanguage(lang),
                  Future<void>.delayed(const Duration(milliseconds: 420)),
                ]);
              } finally {
                if (mounted) setState(() => _langSwitching = null);
              }
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              decoration: BoxDecoration(
                color: on
                    ? context.actionColor.withValues(alpha: 0.06)
                    : context.surfaceColor,
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                border: Border.all(
                  color: on ? context.actionColor : context.borderColor,
                  width: on ? 1.5 : 1,
                ),
              ),
              child: Row(
                children: [
                  Icon(icon,
                      size: 22,
                      color: on ? context.actionColor : context.textSecondary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          lang.label,
                          style: TextStyle(
                            fontSize: AppTheme.fontTitle,
                            fontWeight: FontWeight.w600,
                            color: context.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          desc,
                          style: TextStyle(
                            fontSize: AppTheme.fontSmall,
                            color: context.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    on ? Icons.check_circle_rounded : Icons.circle_outlined,
                    size: 20,
                    color: on ? context.actionColor : context.textTertiary,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Stack(
      children: [
        SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Reveal(
                animation: _enter,
                from: 0.00,
                to: 0.45,
                child: Text(
                  S.tr('用什么语言？'),
                  style: TextStyle(
                    fontSize: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w700,
                    color: context.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _Reveal(
                animation: _enter,
                from: 0.10,
                to: 0.55,
                child: Text(
                  S.tr('之后可以在「设置 → 外观与个性化」里改'),
                  style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    color: context.textTertiary,
                  ),
                ),
              ),
              const SizedBox(height: 26),
              option(AppLanguage.zh, '简体中文', Icons.translate_rounded),
              option(AppLanguage.en, 'English', Icons.language_rounded),
            ],
          ),
        ),
        if (_langSwitching != null)
          Positioned.fill(child: _langOverlay(context)),
      ],
    );
  }

  /// 切换语言时的短暂遮罩：保留原来的加载观感，但不拦截页面结构。
  Widget _langOverlay(BuildContext context) {
    return IgnorePointer(
      child: ColoredBox(
        color: context.scaffoldColor.withValues(alpha: .72),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(height: 10),
              Text(
                S.tr('正在切换语言…'),
                style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  color: context.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- 第六步

  /// 通知与定位分别授权。进入引导页时不申请权限或读取位置。
  /// 用户可以什么都不点直接继续，真正的提醒权限在设置页里还能补。
  Widget _buildPermission(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Reveal(
            animation: _enter,
            from: 0.00,
            to: 0.45,
            child: Text(
              S.tr('按需开启权限'),
              style: TextStyle(
                fontSize: AppTheme.fontDisplay,
                fontWeight: FontWeight.w700,
                color: context.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 8),
          _Reveal(
            animation: _enter,
            from: 0.10,
            to: 0.55,
            child: Text(
              S.tr('这些选项都可以跳过，之后需要时再开启。'),
              style: TextStyle(
                fontSize: AppTheme.fontSmall,
                color: context.textTertiary,
              ),
            ),
          ),
          const SizedBox(height: 26),
          _Reveal(
            animation: _enter,
            from: 0.16,
            to: 0.65,
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: context.surfaceColor,
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                border: Border.all(color: context.borderColor),
              ),
              child: Column(
                children: [
                  _permissionTile(
                    icon: Icons.notifications_active_rounded,
                    title: S.tr('通知'),
                    desc: S.tr('课程、待办与成绩提醒'),
                    value: _notifGranted,
                    status: _notifBusy
                        ? S.tr('正在申请…')
                        : _notifAsked && !_notifGranted
                            ? S.tr('未开启，可稍后设置')
                            : null,
                    onChanged: _notifBusy || _locationBusy || _notifGranted
                        ? null
                        : (_) => _askNotification(),
                  ),
                  Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: context.borderColor),
                  _permissionTile(
                    icon: Icons.my_location_rounded,
                    title: S.tr('位置信息'),
                    desc: S.tr('导航时使用精确位置'),
                    value: _location == 'granted',
                    status: _locationStatus,
                    onChanged:
                        _notifBusy || _locationBusy || _location == 'granted'
                            ? null
                            : (_) => _askLocation(),
                  ),
                  Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: context.borderColor),
                  _permissionTile(
                    icon: Icons.vibration_rounded,
                    title: S.tr('触感反馈'),
                    desc: S.tr('点按时轻微振动'),
                    value: UiPrefs.haptics,
                    onChanged: (v) {
                      UiPrefs.setHaptics(v);
                      if (v) Haptics.fire(UiPrefs.hapticLevel);
                      unawaited(StorageService.saveUiHapticLevel(
                          UiPrefs.hapticLevel));
                      setState(() {});
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String? get _locationStatus {
    if (_locationBusy) return S.tr('正在申请…');
    return switch (_location) {
      'granted' => null,
      'off' => S.tr('点此开启系统定位'),
      'approximate' => S.tr('点此允许精确位置'),
      'blocked' => S.tr('点此前往设置授权'),
      'unavailable' when _locationAsked => S.tr('暂不可用，可手动选点'),
      _ => _locationAsked ? S.tr('未开启，可稍后设置') : null,
    };
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_locationBusy) {
      unawaited(_checkLocation());
    }
  }

  Future<void> _checkLocation() async {
    final status = await CampusLocation.check();
    if (!mounted || _locationBusy) return;
    if (status == 'denied' && _location == 'blocked') return;
    setState(() => _location = status);
  }

  Future<void> _askLocation() async {
    if (_locationBusy || _notifBusy) return;
    setState(() {
      _locationBusy = true;
      _locationAsked = true;
    });
    var status = _location;
    if (const {'blocked', 'approximate', 'off'}.contains(status)) {
      if (!await CampusLocation.settings(status)) status = 'unavailable';
    } else {
      status = await CampusLocation.check(request: true);
    }
    if (!mounted) return;
    setState(() {
      _locationBusy = false;
      _location = status;
    });
  }

  Future<void> _askNotification() async {
    if (_notifBusy) return;
    setState(() => _notifBusy = true);
    // 只申请通知；精确闹钟权限会让系统跳到设置页，留到提醒设置里再要。
    final granted =
        await NotificationService.requestPermission(exactAlarms: false);
    if (!mounted) return;
    setState(() {
      _notifBusy = false;
      _notifAsked = true;
      _notifGranted = granted;
    });
  }

  /// 通用权限行：图标 + 标题 + 说明 + 右侧开关。
  Widget _permissionTile({
    required IconData icon,
    required String title,
    required String desc,
    required bool value,
    required ValueChanged<bool>? onChanged,
    String? status,
  }) {
    return MergeSemantics(
      child: InkWell(
        onTap: onChanged == null ? null : () => onChanged(!value),
        child: Container(
          constraints: const BoxConstraints(minHeight: 76),
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: context.actionColor
                      .withValues(alpha: context.isDark ? 0.20 : 0.10),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                child: Icon(icon, size: 20, color: context.actionColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          height: 1.4,
                          fontSize: AppTheme.fontTitle,
                          fontWeight: FontWeight.w600,
                          color: context.textPrimary,
                        )),
                    const SizedBox(height: 2),
                    Text(status ?? desc,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          height: 1.4,
                          color: context.textSecondary,
                        )),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Switch(value: value, onChanged: onChanged),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- 第七步

  Widget _buildConsent(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Reveal(
            animation: _enter,
            from: 0.00,
            to: 0.45,
            child: Text(
              S.tr('最后一步'),
              style: TextStyle(
                fontSize: AppTheme.fontDisplay,
                fontWeight: FontWeight.w700,
                color: context.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 8),
          _Reveal(
            animation: _enter,
            from: 0.10,
            to: 0.55,
            child: Text(
              S.tr('看清这三件事就可以用了'),
              style: TextStyle(
                fontSize: AppTheme.fontSmall,
                color: context.textTertiary,
              ),
            ),
          ),
          const SizedBox(height: 22),
          _pointRow(context, 0, S.tr('账号密码只发给学校，不经过开发者')),
          _pointRow(context, 1, S.tr('课表、成绩这些数据都存在你的手机上')),
          _pointRow(context, 2, S.tr('图片识别课表会上传一次图片，用完即删')),
          const SizedBox(height: 18),
          AnimatedBuilder(
            animation: _shake,
            builder: (context, child) {
              final p = _shake.value;
              final dx =
                  (p == 0 || p == 1) ? 0.0 : (p * 18 - 9) * (1 - p) * 1.6;
              return Transform.translate(offset: Offset(dx, 0), child: child);
            },
            child: _buildAgreeRow(context),
          ),
        ],
      ),
    );
  }

  Widget _pointRow(BuildContext context, int index, String text) {
    return _Reveal(
      animation: _enter,
      from: 0.15 + index * 0.12,
      to: 0.65 + index * 0.08,
      offset: const Offset(0, 12),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(Icons.check_circle_rounded,
                  size: 17, color: context.actionColor),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: AppTheme.fontBody,
                  height: 1.45,
                  color: context.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAgreeRow(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () {
            Haptics.tap();
            setState(() => _agreed = !_agreed);
          },
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 21,
                  height: 21,
                  decoration: BoxDecoration(
                    color: _agreed ? AppTheme.primaryColor : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color:
                          _agreed ? AppTheme.primaryColor : context.borderColor,
                      width: 1.5,
                    ),
                  ),
                  child: _agreed
                      ? Icon(Icons.check_rounded,
                          size: 15, color: AppTheme.onPrimaryColor)
                      : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    S.tr('我已阅读并同意'),
                    style: TextStyle(
                      fontSize: AppTheme.fontBody,
                      color: context.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Wrap(
          spacing: 2,
          children: [
            _docLink(context, S.tr('《隐私政策》'), S.tr('隐私政策'),
                'assets/legal/privacy_policy.md'),
            _docLink(context, S.tr('《用户协议》'), S.tr('用户协议'),
                'assets/legal/user_agreement.md'),
          ],
        ),
      ],
    );
  }

  Widget _docLink(
      BuildContext context, String label, String title, String assetPath) {
    return TextButton(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LegalDocPage(title: title, assetPath: assetPath),
        ),
      ),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        minimumSize: const Size(0, 30),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: context.actionColor,
        textStyle: const TextStyle(fontSize: AppTheme.fontBody),
      ),
      child: Text(label),
    );
  }

  // ---------------------------------------------------------------- 底栏

  Widget _buildBottom(BuildContext context) {
    final label = switch (_step) {
      0 => S.tr('开始设置'),
      1 => S.tr('继续'),
      2 => S.tr('就这个'),
      3 => S.tr('继续'),
      4 => S.tr('继续'),
      5 => S.tr('继续'),
      _ => S.tr('同意并去登录'),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 24, 16),
      child: Row(
        children: [
          // 回退：一步一屏的流程，没有退路是不讲理的。
          AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: _step == 0 ? 0 : 1,
            child: IgnorePointer(
              ignoring: _step == 0,
              child: TextButton.icon(
                onPressed: _finishing ? null : () => _go(_step - 1),
                icon: const Icon(Icons.chevron_left_rounded, size: 20),
                label: Text(S.tr('上一步')),
                style: TextButton.styleFrom(
                  foregroundColor: context.textSecondary,
                  textStyle: TextStyle(
                      fontFamily:
                          Theme.of(context).textTheme.labelLarge?.fontFamily,
                      fontSize: AppTheme.fontSmall),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: SizedBox(
              height: 52,
              child: _PressScale(
                child: FilledButton(
                  onPressed: _finishing ? null : _next,
                  style: FilledButton.styleFrom(
                    backgroundColor: context.designStyle.isClassic
                        ? AppTheme.primaryColor
                        : context.tokens.ctaFill,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    foregroundColor: context.designStyle.isClassic
                        ? Colors.white
                        : context.tokens.ctaForeground,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    ),
                    textStyle: TextStyle(
                      fontFamily:
                          Theme.of(context).textTheme.labelLarge?.fontFamily,
                      fontSize: AppTheme.fontTitle,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                          child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(label),
                      )),
                      const SizedBox(width: 6),
                      const Icon(Icons.arrow_forward_rounded, size: 18),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ==================================================================== 组件

/// 按下时轻微回弹。用 `Listener` 而不是 `GestureDetector`：
/// 后者会吃掉点击，按钮就点不动了。
class _PressScale extends StatefulWidget {
  const _PressScale({required this.child});

  final Widget child;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _down = false;

  void _set(bool v) {
    if (_down == v) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? 0.975 : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// 出现动画：位移 + 淡入，可按时间片错峰。
class _Reveal extends StatelessWidget {
  const _Reveal({
    required this.animation,
    required this.child,
    this.from = 0,
    this.to = 1,
    this.offset = const Offset(0, 16),
    this.scaleFrom = 1,
  });

  final Animation<double> animation;
  final Widget child;
  final double from;
  final double to;
  final Offset offset;
  final double scaleFrom;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final span = (to - from).abs() < 0.001 ? 1.0 : (to - from);
        final raw = ((animation.value - from) / span).clamp(0.0, 1.0);
        final t = Curves.easeOutCubic.transform(raw);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: offset * (1 - t),
            child: Transform.scale(
              scale: 1 + (scaleFrom - 1) * (1 - t),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// 一个字一个字出现，末尾带一根会闪的竖线。
///
/// 2026-11-28 同学反馈「标题字加载太快」：原来它跟着整页进场 controller 走，
/// 8 个字挤在 300 毫秒里闪完，看着像本来就写在那儿。改成自己的计时器，
/// 每个字 110 毫秒、起步先留 240 毫秒，整句约 1.1 秒读完 —— 才看得出是在写。
class _Typewriter extends StatefulWidget {
  const _Typewriter({
    required this.text,
    required this.style,
  });

  final String text;
  final TextStyle style;

  /// 每个字停留多久。慢了拖，快了看不出在写字。
  static const int msPerChar = 110;

  /// 起步空转一小段，让标志先浮起来再开始写。
  static const int delay = 240;

  @override
  State<_Typewriter> createState() => _TypewriterState();
}

class _TypewriterState extends State<_Typewriter>
    // 两个 controller：打字一个、光标闪一个。只给单 ticker 会直接抛。
    with
        TickerProviderStateMixin {
  late final AnimationController _type = AnimationController(
    vsync: this,
    duration: Duration(
        milliseconds:
            _Typewriter.delay + widget.text.length * _Typewriter.msPerChar),
  );
  late final AnimationController _caret = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  bool _showCaret = true;

  @override
  void initState() {
    super.initState();
    _type.forward();
    _caret.repeat(reverse: true);
    // 写完再让竖线多闪两下，然后淡出 —— 竖线一直闪会像输入框。
    _type.addStatusListener((s) {
      if (s != AnimationStatus.completed) return;
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (mounted) setState(() => _showCaret = false);
      });
    });
  }

  @override
  void dispose() {
    _type.dispose();
    _caret.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total =
        _Typewriter.delay + widget.text.length * _Typewriter.msPerChar;
    return SizedBox(
      height: widget.style.fontSize! * 1.5,
      child: AnimatedBuilder(
        animation: Listenable.merge([_type, _caret]),
        builder: (context, _) {
          final elapsed = _type.value * total;
          final typed = elapsed <= _Typewriter.delay
              ? 0
              : ((elapsed - _Typewriter.delay) / _Typewriter.msPerChar).floor();
          final n = typed.clamp(0, widget.text.length);
          return FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    widget.text.substring(0, n),
                    textAlign: TextAlign.center,
                    style: widget.style,
                  ),
                  // 竖线占位固定宽度，不然每多一个字整句会向左跳一下。
                  SizedBox(
                    width: widget.style.fontSize! * 0.16,
                    child: _showCaret && _caret.value < 0.6
                        ? Padding(
                            padding: EdgeInsets.only(
                                left: widget.style.fontSize! * 0.06),
                            child: Container(
                              width: widget.style.fontSize! * 0.09,
                              height: widget.style.fontSize! * 0.92,
                              color: context.actionColor,
                            ),
                          )
                        : null,
                  ),
                ],
              ));
        },
      ),
    );
  }
}

/// 应用标志：墨黑圆角方块 + 日历，右下角一枚水波小徽标（对应「一卡通 / 电费」）。
/// 走完最后一步时的一下：一个放大的勾，然后才切到登录页。
class _DoneFlash extends StatefulWidget {
  const _DoneFlash();

  @override
  State<_DoneFlash> createState() => _DoneFlashState();
}

class _DoneFlashState extends State<_DoneFlash> with TickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  )..forward();

  late final AnimationController _ring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  )..forward();

  @override
  void dispose() {
    _pop.dispose();
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Material(
        color: context.scaffoldColor,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 132,
                height: 132,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // 一圈向外扩散的光：很轻，只是让那个勾「落」下来。
                    AnimatedBuilder(
                      animation: _ring,
                      builder: (context, _) {
                        final p = Curves.easeOutCubic.transform(_ring.value);
                        return Container(
                          width: 76 + 56 * p,
                          height: 76 + 56 * p,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppTheme.primaryColor
                                .withValues(alpha: 0.16 * (1 - p)),
                          ),
                        );
                      },
                    ),
                    ScaleTransition(
                      scale: CurvedAnimation(
                        parent: _pop,
                        curve: Curves.elasticOut,
                      ),
                      child: Container(
                        width: 76,
                        height: 76,
                        decoration: BoxDecoration(
                          color: AppTheme.primaryColor,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color:
                                  AppTheme.primaryColor.withValues(alpha: 0.30),
                              blurRadius: 26,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: AnimatedBuilder(
                          animation: _pop,
                          builder: (context, _) => CustomPaint(
                            painter: _CheckPainter(_pop.value),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _WelcomeText(progress: _ring),
            ],
          ),
        ),
      ),
    );
  }
}

class _WelcomeText extends StatelessWidget {
  const _WelcomeText({required this.progress});

  final Animation<double> progress;

  @override
  Widget build(BuildContext context) {
    final reveal = progress.drive(CurveTween(
      curve: const Interval(.15, .68, curve: Curves.easeOutCubic),
    ));
    return FadeTransition(
      opacity: reveal,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, .15), end: Offset.zero)
            .animate(reveal),
        child: Text(
          S.tr('掌上锡院'),
          style: TextStyle(
            fontSize: AppTheme.fontTitle,
            fontWeight: FontWeight.w600,
            color: context.textPrimary,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );
  }
}

/// 勾是「画」出来的：两条线按进度描出来，比直接放一个图标有落点。
class _CheckPainter extends CustomPainter {
  _CheckPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Curves.easeOutCubic.transform(progress.clamp(0.0, 1.0));
    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 4.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final a = Offset(size.width * 0.30, size.height * 0.53);
    final b = Offset(size.width * 0.45, size.height * 0.68);
    final c = Offset(size.width * 0.72, size.height * 0.36);
    final mid = p < 0.45 ? p / 0.45 : 1.0;
    canvas.drawLine(a,
        Offset(a.dx + (b.dx - a.dx) * mid, a.dy + (b.dy - a.dy) * mid), paint);
    if (p > 0.45) {
      final second = (p - 0.45) / 0.55;
      canvas.drawLine(
          b,
          Offset(b.dx + (c.dx - b.dx) * second, b.dy + (c.dy - b.dy) * second),
          paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CheckPainter old) => old.progress != progress;
}

/// 欢迎页的大标志：直接用 App 自己的图标，外面加一层会呼吸的投影。
/// 2026-11-28 用户明确要求「首页图片用 app 图标」——之前这里是一个自绘的
/// 黑方块叠日历图标，看着像另一个应用。
class _AppIconMark extends StatefulWidget {
  const _AppIconMark();

  @override
  State<_AppIconMark> createState() => _AppIconMarkState();
}

class _AppIconMarkState extends State<_AppIconMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _float,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(_float.value);
        return Transform.translate(
          offset: Offset(0, -5 * t),
          child: Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color:
                      AppTheme.primaryColor.withValues(alpha: 0.14 + 0.08 * t),
                  blurRadius: 20 + 10 * t,
                  offset: Offset(0, 8 + 4 * t),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Image.asset(
                'assets/images/app_icon.png',
                width: 96,
                height: 96,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const DeerPortrait(size: 96),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TabsStep extends StatefulWidget {
  const _TabsStep({required this.animation});

  final Animation<double> animation;

  @override
  State<_TabsStep> createState() => _TabsStepState();
}

class _TabsStepState extends State<_TabsStep>
    with SingleTickerProviderStateMixin {
  /// 只放可自定义的四个；「我的」是固定页，永远排在最后、不参与拖动。
  late List<NavPage> _order;
  late Set<NavPage> _hidden;
  NavPage _active = NavPage.home;

  /// 编辑态才允许「点一下收起」。平时点标签 = 看它管什么 ——
  /// 上一版把点按直接做成隐藏，手感很糟：想看看介绍，反而把它关掉了。
  bool _editing = false;

  Timer? _cycle;
  late final AnimationController _stage = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 820),
  );

  static const Map<NavPage, _TabInfo> _info = <NavPage, _TabInfo>{
    NavPage.home: _TabInfo(Icons.home_rounded, '首页', '今天有什么，先看这里'),
    NavPage.message: _TabInfo(Icons.inbox_rounded, '消息', '教务、校园要闻、图书馆'),
    NavPage.course: _TabInfo(Icons.calendar_month_rounded, '课表', '按周看，考试和成绩也在'),
    NavPage.service: _TabInfo(Icons.apps_rounded, '服务', '十几个校园服务，收藏常用的'),
    NavPage.user: _TabInfo(Icons.person_rounded, '我的', '账号、外观、小组件'),
  };

  @override
  void initState() {
    super.initState();
    final layout = NavPrefs.layout;
    _order = <NavPage>[
      for (final p in layout.order)
        if (p != kPinnedNavPage) p,
    ];
    if (_order.isEmpty) {
      _order = <NavPage>[
        NavPage.home,
        NavPage.message,
        NavPage.course,
        NavPage.service,
      ];
    }
    _hidden = Set<NavPage>.from(layout.hidden);
    for (final p in _shown) {
      _active = p;
      break;
    }
    _stage.forward();
    _startCycle();
  }

  @override
  void dispose() {
    _cycle?.cancel();
    _stage.dispose();
    super.dispose();
  }

  List<NavPage> get _shown => <NavPage>[
        for (final p in _order)
          if (!_hidden.contains(p)) p
      ];

  void _startCycle() {
    _cycle?.cancel();
    // 自动轮播：没人动手的时候，让它自己把五个标签讲一遍。
    // 2026-11-28 反馈「循环过快」：每页的示意元素本身要 1 秒多才浮齐，
    // 3.2 秒一换等于刚看清就切走。放到 5.2 秒。
    _cycle = Timer.periodic(const Duration(milliseconds: 5200), (_) {
      if (!mounted || _editing) return;
      final shown = _shown;
      if (shown.length < 2) return;
      final i = shown.indexOf(_active);
      _select(shown[(i + 1) % shown.length], haptic: false);
    });
  }

  void _select(NavPage page, {bool haptic = true}) {
    if (page == _active) return;
    if (haptic) Haptics.tap();
    setState(() => _active = page);
    _stage.forward(from: 0);
  }

  void _toggleEditing() {
    Haptics.tap();
    setState(() => _editing = !_editing);
    if (_editing) {
      _cycle?.cancel();
    } else {
      _startCycle();
    }
  }

  void _onReorder(List<NavPage> next) {
    setState(() => _order = next);
    NavPrefs.setOrder(<NavPage>[...next, kPinnedNavPage]);
  }

  void _onTapTab(NavPage page) {
    if (page == kPinnedNavPage) {
      if (_editing) Haptics.tap();
      _select(page);
      return;
    }
    if (!_editing) {
      _select(page);
      return;
    }
    final shown = _shown.length;
    if (!_hidden.contains(page) && shown <= 1) {
      // 再收就一页都不剩了 —— 重震一下表示「不行」，比弹一句提示轻。
      Haptics.tap();
      return;
    }
    final willHide = !_hidden.contains(page);
    setState(() {
      if (willHide) {
        _hidden.add(page);
      } else {
        _hidden.remove(page);
      }
      _active = page;
    });
    Haptics.tap();
    NavPrefs.setHidden(page, willHide);
  }

  @override
  Widget build(BuildContext context) {
    final info = _info[_active]!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Reveal(
            animation: widget.animation,
            from: 0.05,
            to: 0.45,
            offset: const Offset(0, 14),
            child: Text(
              S.tr('五大功能，统一锡院'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTheme.fontHero - 8,
                fontWeight: FontWeight.w700,
                color: context.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 8),
          _Reveal(
            animation: widget.animation,
            from: 0.18,
            to: 0.6,
            offset: const Offset(0, 10),
            child: Text(
              S.tr('掌上锡院功能速览与个性化调整'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTheme.fontBody,
                height: 1.5,
                color: context.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 14),
          // 中间这一块不是留白，是让人「看见」每一页长什么样 ——
          // 每个标签的示意都从它自己的内容里取（课程块、消息行、服务格）。
          Expanded(
            child: _PreviewStage(page: _active, animation: _stage),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                child: Text(
                  S.tr(_editing ? '拖动换位置，点标签收起' : info.desc),
                  key: ValueKey<String>(
                      'hint-${_editing ? 1 : 0}-${_active.id}'),
                  style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    color: context.textTertiary,
                  ),
                ),
              ),
              const Spacer(),
              // 编辑入口做成一个小小的胶囊，不跟主按钮抢注意力。
              GestureDetector(
                onTap: _toggleEditing,
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: _editing
                        ? AppTheme.primaryColor
                        : AppTheme.primaryColor.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _editing ? Icons.check_rounded : Icons.tune_rounded,
                        size: 13,
                        color: _editing
                            ? AppTheme.onPrimaryColor
                            : context.actionColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        S.tr(_editing ? '完成' : '调整'),
                        style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          fontWeight: FontWeight.w600,
                          color: _editing
                              ? AppTheme.onPrimaryColor
                              : context.actionColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _EditableTabBar(
            order: _order,
            hidden: _hidden,
            active: _active,
            editing: _editing,
            onReorder: _onReorder,
            onTap: _onTapTab,
          ),
          const SizedBox(height: 8),
          Text(
            S.tr('以后在「设置 → 外观 → 底部导航」里还能改'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppTheme.fontCaption,
              color: context.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

/// 中间那块「示意的手机」。每个标签的图画都从它自己的核心元素里长出来：
/// 首页是几节今天要上的课，消息是几条新通知，课表是格子，服务是图标宫格，
/// 我是头像加两行设置。都不用文字解释 —— 让人一眼看见它长什么样。
class _PreviewStage extends StatelessWidget {
  const _PreviewStage({required this.page, required this.animation});

  final NavPage page;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = Curves.easeOutCubic
            .transform(animation.value.clamp(0.0, 1.0).toDouble());
        return Container(
          decoration: BoxDecoration(
            color: context.scaffoldColor,
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            border: Border.all(color: context.borderColor),
          ),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: ClipRect(
            // 小屏（或分屏）时整块示意图等比缩小，而不是撑破卡片。
            child: LayoutBuilder(
              builder: (context, cons) {
                const designH = 300.0;
                if (cons.maxHeight >= designH - 20) {
                  return _body(context, t, isDark);
                }
                return FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: cons.maxWidth,
                    height: designH,
                    child: _body(context, t, isDark),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _body(BuildContext context, double t, bool isDark) {
    switch (page) {
      case NavPage.home:
        return _home(context, t, isDark);
      case NavPage.message:
        return _message(context, t, isDark);
      case NavPage.course:
        return _course(context, t);
      case NavPage.service:
        return _service(context, t, isDark);
      case NavPage.user:
        return _user(context, t, isDark);
    }
  }

  /// 0 → 1 的进场：`delay` 之后才开始，走 0.42 的窗口。
  Widget _in(
    double t,
    double delay,
    Widget child, {
    Offset from = const Offset(0, 20),
    double scaleFrom = 1.0,
  }) {
    final local = ((t - delay) / 0.42).clamp(0.0, 1.0);
    final c = Curves.easeOutCubic.transform(local);
    return Opacity(
      opacity: c,
      child: Transform.translate(
        offset: from * (1 - c),
        child: Transform.scale(
          scale: scaleFrom + (1 - scaleFrom) * c,
          child: child,
        ),
      ),
    );
  }

  Widget _card(BuildContext context, {required Widget child}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: context.borderColor),
      ),
      child: child,
    );
  }

  Widget _home(BuildContext context, double t, bool isDark) {
    return Center(
      child: SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _in(
              t,
              0,
              Row(
                children: [
                  Text(S.tr('第 12 周 · 周二'),
                      style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          fontWeight: FontWeight.w600,
                          color: context.textTertiary)),
                  const Spacer(),
                  Text(S.tr('今天 4 节'),
                      style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          color: context.textTertiary)),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _in(
              t,
              0.10,
              _card(
                context,
                child: Row(
                  children: [
                    _timeColumn(context, '08:00', '09:40'),
                    const SizedBox(width: 10),
                    Container(
                      width: 3,
                      height: 34,
                      decoration: BoxDecoration(
                        color: const Color(0xFF4C6FFF),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(S.tr('高等数学（下）'),
                              style: TextStyle(
                                  fontSize: AppTheme.fontSmall,
                                  fontWeight: FontWeight.w600,
                                  color: context.textPrimary)),
                          const SizedBox(height: 3),
                          Text(S.tr('思贤楼 A203 · 王老师'),
                              style: TextStyle(
                                  fontSize: AppTheme.fontCaption,
                                  color: context.textTertiary)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            _in(
              t,
              0.22,
              _card(
                context,
                child: Row(
                  children: [
                    _timeColumn(context, '10:10', '11:50'),
                    const SizedBox(width: 10),
                    Container(
                      width: 3,
                      height: 34,
                      decoration: BoxDecoration(
                        color: const Color(0xFF16A34A),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(S.tr('大学物理实验'),
                              style: TextStyle(
                                  fontSize: AppTheme.fontSmall,
                                  fontWeight: FontWeight.w600,
                                  color: context.textPrimary)),
                          const SizedBox(height: 3),
                          Text(S.tr('实验楼 305 · 李老师'),
                              style: TextStyle(
                                  fontSize: AppTheme.fontCaption,
                                  color: context.textTertiary)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            _in(
              t,
              0.34,
              _card(
                context,
                child: Row(
                  children: [
                    _timeColumn(context, '14:00', '15:40'),
                    const SizedBox(width: 10),
                    Container(
                      width: 3,
                      height: 34,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(S.tr('数字电路'),
                              style: TextStyle(
                                  fontSize: AppTheme.fontSmall,
                                  fontWeight: FontWeight.w600,
                                  color: context.textPrimary)),
                          const SizedBox(height: 3),
                          Text(S.tr('思贤楼 B108 · 周老师'),
                              style: TextStyle(
                                  fontSize: AppTheme.fontCaption,
                                  color: context.textTertiary)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            _in(
              t,
              0.46,
              Row(
                children: [
                  Icon(Icons.notifications_none_rounded,
                      size: 13, color: context.textTertiary),
                  const SizedBox(width: 6),
                  Text(S.tr('还有 1 节：19:00 自习'),
                      style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          color: context.textTertiary)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _timeColumn(BuildContext context, String begin, String end) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(begin,
            style: TextStyle(
                fontSize: AppTheme.fontCaption,
                fontWeight: FontWeight.w600,
                color: context.textPrimary)),
        Text(end,
            style: TextStyle(
                fontSize: AppTheme.fontCaption - 1,
                color: context.textTertiary)),
      ],
    );
  }

  Widget _message(BuildContext context, double t, bool isDark) {
    final rows = <List<String>>[
      <String>[S.tr('教务处'), S.tr('关于 2026-2027 第一学期期末考试安排的通知')],
      <String>[S.tr('校园要闻'), S.tr('图书馆延长开放时间，考试周通宵自习室开放')],
      <String>[S.tr('图书馆'), S.tr('你借的三本书将在 3 天后到期')],
    ];
    final colors = <Color>[
      const Color(0xFF4C6FFF),
      const Color(0xFFF59E0B),
      const Color(0xFF16A34A),
    ];
    return Column(
      // 内容竖直居中：卡里下方不留一大块空白。
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _in(
          t,
          0,
          Row(
            children: [
              Text(S.tr('今天收到 3 条'),
                  style: TextStyle(
                      fontSize: AppTheme.fontCaption,
                      fontWeight: FontWeight.w600,
                      color: context.textTertiary)),
              const Spacer(),
              Text(S.tr('来自 11 个栏目'),
                  style: TextStyle(
                      fontSize: AppTheme.fontCaption,
                      color: context.textTertiary)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        for (int i = 0; i < rows.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _in(
              t,
              0.10 + i * 0.12,
              _card(
                context,
                child: Row(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: colors[i].withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(Icons.campaign_rounded,
                          size: 14, color: colors[i]),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(rows[i][1],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: AppTheme.fontSmall,
                                  color: context.textPrimary)),
                          const SizedBox(height: 3),
                          Text(rows[i][0],
                              style: TextStyle(
                                  fontSize: AppTheme.fontCaption,
                                  color: context.textTertiary)),
                        ],
                      ),
                    ),
                    if (i == 0)
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: Color(0xFFEF4444),
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              ),
              from: const Offset(26, 0),
            ),
          ),
      ],
    );
  }

  Widget _course(BuildContext context, double t) {
    // 2026-11-28 同学原话：「课表的素材完全不对，看不出来是课表」。
    // 上一版只画了彩色小块（没有节次、没有日期、没有课名），确实只是一堆格子。
    // 这一版按真课表的骨架画：左边节次轴、上面星期轴、今天那列加浅色底，
    // 每个格子里写课名和教室 —— 一眼就是一张课表。
    const days = ['一', '二', '三', '四', '五'];
    const slots = ['1-2 节', '3-4 节', '5-6 节', '7-8 节'];
    // [列, 行, 跨行, 颜色, 课名, 教室]
    final blocks = <List<Object>>[
      [0, 0, 2, 0xFF4C6FFF, S.tr('高数'), 'A203'],
      [2, 0, 1, 0xFF16A34A, S.tr('电路'), 'B108'],
      [3, 1, 2, 0xFFF59E0B, S.tr('英语'), 'C305'],
      [0, 2, 1, 0xFF9333EA, S.tr('大物'), S.tr('实验楼')],
      [1, 3, 1, 0xFF0EA5E9, S.tr('体育'), S.tr('田径场')],
    ];
    const today = 1; // 周二

    Widget cell(int c, int r) => Container(
          margin: const EdgeInsets.all(1.5),
          decoration: BoxDecoration(
            color: c == today
                ? AppTheme.primaryColor.withValues(alpha: 0.05)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: context.borderColor),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _in(
          t,
          0,
          Row(
            children: [
              Text(S.tr('第 12 周'),
                  style: TextStyle(
                      fontSize: AppTheme.fontCaption,
                      fontWeight: FontWeight.w600,
                      color: context.textSecondary)),
              const Spacer(),
              Text(S.tr('周二 · 今天 4 节'),
                  style: TextStyle(
                      fontSize: AppTheme.fontCaption,
                      color: context.textTertiary)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (context, cons) {
              const gutter = 34.0;
              final cellW = (cons.maxWidth - gutter) / 5;
              const headH = 18.0;
              final cellH = (cons.maxHeight - headH) / 4;
              return Stack(
                children: [
                  // 网格底色
                  for (int r = 0; r < 4; r++)
                    for (int c = 0; c < 5; c++)
                      Positioned(
                        left: gutter + c * cellW,
                        top: headH + r * cellH,
                        width: cellW,
                        height: cellH,
                        child: cell(c, r),
                      ),
                  // 星期轴
                  for (int c = 0; c < 5; c++)
                    Positioned(
                      left: gutter + c * cellW,
                      top: 0,
                      width: cellW,
                      height: headH,
                      child: Center(
                        child: Text(S.tr('周${days[c]}'),
                            style: TextStyle(
                                fontSize: AppTheme.fontCaption - 1,
                                fontWeight: c == today
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                                color: c == today
                                    ? AppTheme.primaryColor
                                    : context.textTertiary)),
                      ),
                    ),
                  // 第一节次轴
                  for (int r = 0; r < 4; r++)
                    Positioned(
                      left: 0,
                      top: headH + r * cellH,
                      width: gutter,
                      height: cellH,
                      child: Center(
                        child: Text(slots[r].split(' ').first,
                            style: TextStyle(
                                fontSize: AppTheme.fontCaption - 1,
                                color: context.textTertiary)),
                      ),
                    ),
                  // 课程块：课名 + 教室
                  for (int i = 0; i < blocks.length; i++)
                    Positioned(
                      left: gutter + (blocks[i][0] as int) * cellW + 1.5,
                      top: headH + (blocks[i][1] as int) * cellH + 1.5,
                      width: cellW - 3,
                      height: (blocks[i][2] as int) * cellH - 3,
                      child: _in(
                        t,
                        0.12 + i * 0.09,
                        // 圆角 + 左侧粗色条：不能用 Border 混色（Flutter 会断言
                        // 「borderRadius 只能配统一颜色的边框」），所以色条画在内部。
                        ClipRRect(
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Color(blocks[i][3] as int)
                                  .withValues(alpha: 0.14),
                              border: Border.all(
                                  color: Color(blocks[i][3] as int)
                                      .withValues(alpha: 0.45),
                                  width: 0.8),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Container(
                                    width: 2.5,
                                    color: Color(blocks[i][3] as int)),
                                Expanded(
                                  child: Padding(
                                    padding:
                                        const EdgeInsets.fromLTRB(4, 4, 3, 3),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(blocks[i][4] as String,
                                            maxLines: 2,
                                            overflow: TextOverflow.clip,
                                            style: TextStyle(
                                                fontSize:
                                                    AppTheme.fontCaption - 1,
                                                height: 1.15,
                                                fontWeight: FontWeight.w600,
                                                color: Color(
                                                    blocks[i][3] as int))),
                                        const SizedBox(height: 2),
                                        Text(blocks[i][5] as String,
                                            maxLines: 1,
                                            overflow: TextOverflow.clip,
                                            style: TextStyle(
                                                fontSize:
                                                    AppTheme.fontCaption - 3,
                                                height: 1.1,
                                                color: context.textTertiary)),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        scaleFrom: 0.86,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        _in(
          t,
          0.58,
          Text(S.tr('点格子看这周的课；考试和成绩也在这页下面'),
              style: TextStyle(
                  fontSize: AppTheme.fontCaption, color: context.textTertiary)),
        ),
      ],
    );
  }

  Widget _service(BuildContext context, double t, bool isDark) {
    final tiles = <List<Object>>[
      [Icons.grid_view_rounded, S.tr('空教室'), 0xFF4C6FFF],
      [Icons.print_rounded, S.tr('云打印'), 0xFF16A34A],
      [Icons.school_rounded, S.tr('成绩'), 0xFFF59E0B],
      [Icons.menu_book_rounded, S.tr('教材'), 0xFF9333EA],
      [Icons.credit_card_rounded, S.tr('一卡通'), 0xFF0EA5E9],
      [Icons.local_library_rounded, S.tr('资源'), 0xFFEF4444],
      [Icons.event_note_rounded, S.tr('考试'), 0xFF14B8A6],
      [Icons.bolt_rounded, S.tr('电费'), 0xFFF97316],
      [Icons.more_horiz_rounded, S.tr('更多'), 0xFF6B7280],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _in(
          t,
          0,
          Text(S.tr('常用的可以收藏，就会一直排在最前面'),
              style: TextStyle(
                  fontSize: AppTheme.fontCaption, color: context.textTertiary)),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (context, cons) {
              final w = cons.maxWidth / 3;
              return Wrap(
                children: [
                  for (int i = 0; i < tiles.length; i++)
                    SizedBox(
                      width: w,
                      height: cons.maxHeight / 3,
                      child: _in(
                        t,
                        0.08 + i * 0.06,
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: Color(tiles[i][2] as int)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Icon(tiles[i][0] as IconData,
                                  size: 18, color: Color(tiles[i][2] as int)),
                            ),
                            const SizedBox(height: 5),
                            Text(tiles[i][1] as String,
                                style: TextStyle(
                                    fontSize: AppTheme.fontCaption - 1,
                                    color: context.textSecondary)),
                          ],
                        ),
                        from: const Offset(0, 14),
                        scaleFrom: 0.7,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _user(BuildContext context, double t, bool isDark) {
    return Column(
      // 内容竖直居中：卡里下方不留一大块空白。
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _in(
          t,
          0,
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(alpha: 0.08),
                  shape: BoxShape.circle,
                  border: Border.all(color: context.borderColor),
                ),
                child: Icon(Icons.person_rounded,
                    size: 24, color: context.textTertiary),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(S.tr('2023 级 · 电气工程'),
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          fontWeight: FontWeight.w600,
                          color: context.textPrimary)),
                  const SizedBox(height: 3),
                  Text(S.tr('登录后显示你的名字'),
                      style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          color: context.textTertiary)),
                ],
              ),
            ],
          ),
          scaleFrom: 0.86,
        ),
        const SizedBox(height: 16),
        for (final row in <List<Object>>[
          [Icons.person_outline_rounded, S.tr('账号与登录')],
          [Icons.palette_outlined, S.tr('外观：配色、背景、圆角')],
          [Icons.widgets_outlined, S.tr('桌面小组件')],
          [Icons.tune_rounded, S.tr('页面设置：显隐与顺序')],
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _in(
              t,
              0.12 + row[1].toString().length * 0.02,
              _card(
                context,
                child: Row(
                  children: [
                    Icon(row[0] as IconData,
                        size: 15, color: context.textSecondary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(row[1] as String,
                          style: TextStyle(
                              fontSize: AppTheme.fontSmall,
                              color: context.textPrimary)),
                    ),
                    Icon(Icons.chevron_right_rounded,
                        size: 15, color: context.textTertiary),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 底部那条导航本身可编辑：长按拖动换顺序；「调整」态下点一下收起/放回。
/// 平时点它只是切到那一页的介绍 —— 上一版把两者混在一起，手感很差。
class _EditableTabBar extends StatefulWidget {
  const _EditableTabBar({
    required this.order,
    required this.hidden,
    required this.active,
    required this.editing,
    required this.onReorder,
    required this.onTap,
  });

  final List<NavPage> order;
  final Set<NavPage> hidden;
  final NavPage active;
  final bool editing;
  final ValueChanged<List<NavPage>> onReorder;
  final ValueChanged<NavPage> onTap;

  @override
  State<_EditableTabBar> createState() => _EditableTabBarState();
}

class _EditableTabBarState extends State<_EditableTabBar> {
  static const Map<NavPage, _TabInfo> _info = _TabsStepState._info;

  void _handleReorder(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex -= 1;
    final next = List<NavPage>.from(widget.order);
    final moved = next.removeAt(oldIndex);
    next.insert(newIndex, moved);
    Haptics.tap();
    widget.onReorder(next);
  }

  @override
  Widget build(BuildContext context) {
    final itemW = (MediaQuery.sizeOf(context).width - 48 - 12) / 5;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      height: widget.editing ? 92 : 86,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        border: Border.all(
          color: widget.editing ? AppTheme.primaryColor : context.borderColor,
          width: widget.editing ? 1.4 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: context.isDark ? 0.32 : 0.05),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: ReorderableListView.builder(
              scrollDirection: Axis.horizontal,
              buildDefaultDragHandles: false,
              itemCount: widget.order.length,
              onReorder: _handleReorder,
              proxyDecorator: (child, index, anim) => Material(
                color: Colors.transparent,
                child: Transform.scale(scale: 1.06, child: child),
              ),
              itemBuilder: (context, i) {
                final page = widget.order[i];
                return ReorderableDelayedDragStartListener(
                  key: ValueKey<String>('bar-${page.id}'),
                  index: i,
                  child: SizedBox(
                    width: itemW,
                    child: _item(context, page, i),
                  ),
                );
              },
            ),
          ),
          SizedBox(
            width: itemW,
            child: _item(context, kPinnedNavPage, widget.order.length),
          ),
        ],
      ),
    );
  }

  Widget _item(BuildContext context, NavPage page, int slot) {
    final info = _info[page]!;
    final hidden = widget.hidden.contains(page);
    final active = widget.active == page;
    final isPinned = page == kPinnedNavPage;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => widget.onTap(page),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 220),
        opacity: hidden ? 0.34 : 1,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? AppTheme.primaryColor.withValues(alpha: 0.07)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.max,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedScale(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    scale: active ? 1.12 : 1,
                    child: _tabIcon(context, page, info.icon, 19),
                  ),
                  if (widget.editing && !isPinned)
                    Positioned(
                      right: -8,
                      top: -6,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: hidden
                              ? AppTheme.primaryColor
                              : context.textTertiary,
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: context.surfaceColor, width: 1.4),
                        ),
                        child: Icon(
                          hidden ? Icons.add_rounded : Icons.remove_rounded,
                          size: 9,
                          color: hidden
                              ? AppTheme.onPrimaryColor
                              : context.surfaceColor,
                        ),
                      ),
                    ),
                  if (isPinned)
                    Positioned(
                      right: -6,
                      top: -5,
                      child: Icon(
                        Icons.lock_rounded,
                        size: 10,
                        color: context.textTertiary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                S.tr(info.name),
                maxLines: 1,
                style: TextStyle(
                  fontSize: AppTheme.fontCaption,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: active ? AppTheme.primaryColor : context.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 首页那一格直接用 App 图标：引导页里出现的是「你要装的那个东西」本身。
Widget _tabIcon(
  BuildContext context,
  NavPage page,
  IconData icon,
  double size,
) {
  if (page == NavPage.home) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.28),
      child: Image.asset(
        'assets/images/app_icon.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => DeerPortrait(size: size),
      ),
    );
  }
  return Icon(
    icon,
    size: size,
    color: AppTheme.primaryColor.withValues(alpha: 0.9),
  );
}

class _TabInfo {
  const _TabInfo(this.icon, this.name, this.desc);
  final IconData icon;
  final String name;
  final String desc;
}

/// 演示用的底部导航：跟着上面的拖动 / 隐藏实时变化，选中项有淡底 + 上浮。
class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.title,
    required this.desc,
    required this.icons,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String desc;
  final List<IconData> icons;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        scale: selected ? 1.02 : 1,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
          decoration: BoxDecoration(
            color: context.surfaceColor,
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            border: Border.all(
              color: selected ? context.actionColor : context.borderColor,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 迷你示意：一排小格子 + 底部导航点。
              Container(
                height: 74,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: context.scaffoldColor,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          for (int i = 0; i < 3; i++)
                            Expanded(
                              child: Container(
                                margin: const EdgeInsets.only(right: 4),
                                decoration: BoxDecoration(
                                  color: context.surfaceColor,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    // 底部导航示意：第一项是当前页（主题色），其余灰。
                    // 两种模式各自一行，直观看出入口数量差别。
                    Container(
                      padding: const EdgeInsets.only(top: 5),
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: context.borderColor),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          for (var i = 0; i < icons.length; i++)
                            Icon(icons[i],
                                size: 13,
                                color: i == 0
                                    ? context.actionColor
                                    : context.textTertiary),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: AppTheme.fontTitle,
                        fontWeight: FontWeight.w600,
                        color: context.textPrimary,
                      ),
                    ),
                  ),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected
                            ? context.actionColor
                            : context.borderColor,
                        width: 1.6,
                      ),
                    ),
                    child: selected
                        ? Center(
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: context.actionColor,
                              ),
                            ),
                          )
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                desc,
                style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  color: context.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 引导页第三步的导航栏形态卡片：直观对比「底部导航栏」与「侧边磁吸灵动条」。
class _NavBarModeCard extends StatelessWidget {
  const _NavBarModeCard({
    super.key,
    required this.mode,
    required this.title,
    required this.desc,
    required this.icons,
    required this.selected,
    required this.onTap,
  });

  final NavBarMode mode;
  final String title;
  final String desc;
  final List<IconData> icons;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isEdge = mode == NavBarMode.edgeMagneticIsland;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        scale: selected ? 1.02 : 1,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          decoration: BoxDecoration(
            color: context.surfaceColor,
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            border: Border.all(
              color: selected ? context.actionColor : context.borderColor,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 迷你示意：左侧/主体为内容块，右侧或底部为对应导航栏形态。
              Container(
                height: 70,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: context.scaffoldColor,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                child: isEdge
                    ? Stack(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 8, 26, 8),
                            child: Column(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: context.surfaceColor,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Expanded(
                                  flex: 2,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: context.surfaceColor,
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: context.surfaceColor,
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // 右边缘贴边磁吸灵动条示意
                          Align(
                            alignment: Alignment.centerRight,
                            child: Container(
                              width: 19,
                              height: 54,
                              decoration: BoxDecoration(
                                color: context.actionColor,
                                borderRadius: const BorderRadius.horizontal(
                                  left: Radius.circular(12),
                                ),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Column(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  for (var i = 0; i < icons.length; i++)
                                    Container(
                                      width: i == 0 ? 7 : 4.5,
                                      height: i == 0 ? 7 : 4.5,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: i == 0
                                            ? Colors.white
                                            : Colors.white
                                                .withValues(alpha: 0.45),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      )
                    : Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  for (int i = 0; i < 2; i++)
                                    Expanded(
                                      child: Container(
                                        margin: EdgeInsets.only(
                                            right: i == 0 ? 5 : 0),
                                        decoration: BoxDecoration(
                                          color: context.surfaceColor,
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 4),
                              decoration: BoxDecoration(
                                color: context.surfaceColor,
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(color: context.borderColor),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  for (var i = 0; i < icons.length; i++)
                                    Icon(
                                      icons[i],
                                      size: 11,
                                      color: i == 0
                                          ? context.actionColor
                                          : context.textTertiary,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppTheme.fontBody,
                        fontWeight: FontWeight.w600,
                        color: context.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected
                            ? context.actionColor
                            : context.borderColor,
                        width: 1.6,
                      ),
                    ),
                    child: selected
                        ? Center(
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: context.actionColor,
                              ),
                            ),
                          )
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                desc,
                style: TextStyle(
                  fontSize: AppTheme.fontCaption,
                  color: context.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
