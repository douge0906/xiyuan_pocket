import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/storage_service.dart';
import 'home_layout_settings_page.dart';
import 'nav_bar_settings_page.dart';
import 'service_settings_page.dart';
import 'tools/course_table_settings_page.dart';
import 'contributors_page.dart';
import 'display_settings_page.dart';
import 'general_settings_page.dart';
import 'legal_doc_page.dart';
import 'message_settings_page.dart';
// v1.0.9：通知提醒与课程提醒两个页面已合并为一个（用户需求 #9：
// 「通知提醒和课程提醒合并」）。旧的两个页面仍留在仓库里但不再有
// 任何入口 —— 合并页 notification_reminder_page.dart 覆盖了它们
// 的全部能力，且把「权限在哪」和「开关在哪」放在同一屏。
import 'notification_reminder_page.dart';
import 'widget_hub_page.dart';

import '../services/app_cache.dart';
import '../services/app_locale.dart';
import '../services/app_update_service.dart';
import '../services/legal_consent.dart';
import '../theme/app_theme.dart';
import '../widgets/settings_rows.dart';
import 'feedback_dialog.dart';

/// 页面布局直接打开对应编辑器。通用偏好、消息、支持与数据分别分组。
class SettingsPage extends StatefulWidget {
  /// [wipe] = false 只退出账号；true 连本机数据一起清空。
  final Future<void> Function({bool wipe}) onLogout;
  final bool signedIn;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode) onThemeChanged;

  /// 当前主题色（外部 ValueNotifier，便于本页与全局同步）。
  final ValueNotifier<Color> primaryColor;
  final Future<void> Function(Color) onPrimaryChanged;

  const SettingsPage({
    super.key,
    required this.onLogout,
    required this.themeMode,
    required this.onThemeChanged,
    required this.primaryColor,
    required this.onPrimaryChanged,
    this.signedIn = true,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  /// 缓存占用字节数（null = 还没算完）。
  int? _cacheBytes;

  /// 版本号。
  String _version = '';
  bool _working = false;
  bool _languageOpen = false;
  bool _loadingServices = false;

  Future<void> _openServiceManager() async {
    if (_loadingServices) return;
    _loadingServices = true;
    try {
      final hidden = await ServiceSettingsPage.managedHidden();
      final favorites = await StorageService.loadFavoriteServices();
      final grouped = await StorageService.loadServicesGrouped();
      final sortMode = await StorageService.loadServiceSortMode();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      _push(ServiceSettingsPage(
        hidden: hidden,
        favorites: favorites,
        grouped: grouped,
        sortMode: sortMode,
      ));
    } catch (_) {
      if (mounted) _status(S.tr('操作失败，请重试'));
    } finally {
      _loadingServices = false;
    }
  }

  Widget _layoutShortcuts() {
    final items = [
      (
        Icons.dashboard_outlined,
        S.t('display_home'),
        () => _push(const HomeLayoutSettingsPage())
      ),
      (
        Icons.calendar_month_outlined,
        S.t('item_course_style'),
        () => _push(const CourseTableSettingsPage.appearance())
      ),
      (Icons.apps_rounded, S.t('item_service_manager'), _openServiceManager),
      (
        Icons.view_agenda_outlined,
        S.t('display_nav'),
        () => _push(const NavBarSettingsPage())
      ),
    ];
    final ink = context.settingsAccent;
    final stacked = MediaQuery.sizeOf(context).width /
                MediaQuery.textScalerOf(context).scale(1) <
            345 ||
        AppLocale.current == AppLanguage.en;
    return SettingsCard(children: [
      for (var i = 0; i < items.length; i += 2) ...[
        if (i > 0) Divider(height: 1, color: context.borderColor),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (column, (icon, title, open))
                  in items.skip(i).take(2).indexed) ...[
                if (column == 1)
                  VerticalDivider(width: 1, color: context.borderColor),
                Expanded(
                  child: InkWell(
                    onTap: open,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 64),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 10),
                      child: Flex(
                          direction: stacked ? Axis.vertical : Axis.horizontal,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icon, color: ink, size: 21),
                            const SizedBox(width: AppTheme.gapSm, height: 5),
                            Text(title,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: context.textPrimary,
                                    fontSize: AppTheme.fontBody,
                                    fontWeight: FontWeight.w500)),
                          ]),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ]);
  }

  Future<void> _selectLanguage(AppLanguage language) async {
    setState(() => _languageOpen = false);
    await AppLocale.setLanguage(language);
    if (mounted) setState(() {});
  }

  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    _refreshStatus();
  }

  /// 只查两项：缓存大小（清理确认框要用）与版本号（页脚要用）。
  ///
  /// 各自 try/catch：查不到就是留空，绝不能因为一项失败就整页打不开
  /// （设置页进不去 = 用户彻底没法退出登录）。
  Future<void> _refreshStatus() async {
    int? cache;
    try {
      cache = await AppCache.sizeBytes();
    } catch (_) {}

    String version = '';
    try {
      version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _cacheBytes = cache;
      _version = version;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_working,
      child: Scaffold(
        backgroundColor: context.scaffoldColor,
        appBar: AppBar(
          title: Text(S.t('set_title'),
              style: const TextStyle(
                  fontSize: AppTheme.fontTitle, fontWeight: FontWeight.w600)),
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
        ),
        // 🔴 SafeArea 必须加：底部那行备案号在 Android 15（targetSdk 35）
        // 强制 edge-to-edge 后会被系统导航条压住 —— 那是合规硬伤。
        body: SafeArea(
          top: false,
          child: IgnorePointer(
            ignoring: _working,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              children: [
                if (_working) const LinearProgressIndicator(),
                SettingsSectionLabel(S.tr('页面布局')),
                _layoutShortcuts(),
                SettingsSectionLabel(S.tr('显示与交互')),
                SettingsCard(
                    children: settingsWithDividers(context, [
                  SettingsEntryRow(
                    icon: Icons.palette_outlined,
                    title: S.tr('外观与字体'),
                    onTap: () => _push(const DisplaySettingsPage()),
                  ),
                  SettingsEntryRow(
                    icon: Icons.vibration_rounded,
                    title: S.tr('触感与动效'),
                    onTap: () => _push(const GeneralSettingsPage()),
                  ),
                  InlineSelect(
                    icon: Icons.language_rounded,
                    title: S.t('set_language'),
                    currentLabel: AppLocale.current.label,
                    open: _languageOpen,
                    onToggle: () =>
                        setState(() => _languageOpen = !_languageOpen),
                    options: [
                      for (final language in AppLanguage.values)
                        InlineSelectOption(
                          label: language.label,
                          selected: AppLocale.current == language,
                          onTap: () => _selectLanguage(language),
                        ),
                    ],
                  ),
                ])),
                SettingsSectionLabel(S.tr('消息与桌面')),
                SettingsCard(
                  children: settingsWithDividers(context, [
                    SettingsEntryRow(
                      icon: Icons.notifications_active_outlined,
                      title: S.t('item_notifications'),
                      onTap: () => _push(const NotificationReminderPage()),
                    ),
                    SettingsEntryRow(
                      icon: Icons.inbox_outlined,
                      title: S.t('item_message'),
                      onTap: () => _push(const MessageSettingsPage()),
                    ),
                    SettingsEntryRow(
                      icon: Icons.widgets_outlined,
                      title: S.tr('桌面小组件'),
                      onTap: () => _push(const WidgetHubPage()),
                    ),
                  ]),
                ),
                // ==================== 帮助与反馈 ====================
                SettingsSectionLabel(S.tr('帮助与关于')),
                SettingsCard(
                  children: settingsWithDividers(context, [
                    SettingsEntryRow(
                      icon: Icons.feedback_outlined,
                      title: S.t('item_feedback'),
                      onTap: () => showFeedbackDialog(context),
                    ),
                    if (kLegalContactEmail.isNotEmpty)
                      SettingsEntryRow(
                        icon: Icons.mail_outline_rounded,
                        title: S.t('item_contact'),
                        onTap: _contactEmail,
                      ),
                    SettingsEntryRow(
                      icon: Icons.movie_filter_outlined,
                      title: S.tr('贡献者'),
                      onTap: () => _push(const ContributorsPage()),
                    ),
                    SettingsEntryRow(
                      icon: Icons.system_update_outlined,
                      title: S.t('item_check_update'),
                      value: _checkingUpdate
                          ? S.tr('正在检查…')
                          : _version.isEmpty
                              ? null
                              : 'v$_version',
                      onTap: _checkingUpdate || _working ? null : _checkUpdate,
                    ),
                  ]),
                ),

                SettingsSectionLabel(S.tr('隐私与协议')),
                SettingsCard(
                    children: settingsWithDividers(context, [
                  SettingsEntryRow(
                    icon: Icons.privacy_tip_outlined,
                    title: S.t('item_privacy'),
                    onTap: () => _openLegal(
                        S.t('item_privacy'), 'assets/legal/privacy_policy.md'),
                  ),
                  // 2026-12-07：个人信息收集清单单独给一页。
                  // 隐私政策是"法律文本"，这张表是"给人看的"，两者不适合挤在一页。
                  SettingsEntryRow(
                    icon: Icons.checklist_rtl_rounded,
                    title: S.tr('个人信息收集清单'),
                    onTap: () => _openLegal(S.tr('个人信息收集清单'),
                        'assets/legal/data_and_permissions.md'),
                  ),
                  SettingsEntryRow(
                    icon: Icons.description_outlined,
                    title: S.t('item_terms'),
                    onTap: () => _openLegal(
                        S.t('item_terms'), 'assets/legal/user_agreement.md'),
                  ),
                ])),
                SettingsSectionLabel(S.tr('本机数据')),

                SettingsCard(
                  children: settingsWithDividers(context, [
                    SettingsEntryRow(
                      icon: Icons.cleaning_services_outlined,
                      title: S.t('item_clear_cache'),
                      value: _cacheBytes == null
                          ? null
                          : AppCache.format(_cacheBytes!),
                      onTap: _working ? null : _confirmClearCache,
                    ),
                    SettingsEntryRow(
                      icon: Icons.delete_forever_outlined,
                      title: S.t('item_clear_all'),
                      onTap: _working ? null : _confirmClearData,
                    ),
                  ]),
                ),

                const SizedBox(height: 20),
                if (widget.signedIn)
                  Material(
                    color: Colors.transparent,
                    child: Ink(
                      decoration: BoxDecoration(
                        color: context.cardColor,
                        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                        border: Border.all(
                          color: AppTheme.cardStrokeColor(context.isDark),
                        ),
                        boxShadow: AppTheme.cardShadowFor(context.isDark),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                        onTap: _working ? null : _confirmLogout,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Center(
                            child: Text(
                              S.t('item_logout'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: AppTheme.fontBody,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.danger,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                const SizedBox(height: 16),
                // 版本号 + 备案号合并成一行：两个都是「看着但不用点」的信息，
                // 分两行放就是多一行噪音。
                InkWell(
                  onTap: _openIcp,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                    child: Text(
                      _version.isEmpty
                          ? kIcpNumber
                          : 'v$_version · $kIcpNumber',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          color: context.textTertiary),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _push(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  Future<bool> _confirm(
    String title,
    String message,
    String action, {
    bool destructive = false,
  }) async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Row(children: [
            Expanded(child: Text(title)),
            IconButton(
              tooltip: S.tr('关闭'),
              onPressed: () => Navigator.of(ctx).pop(false),
              icon: const Icon(Icons.close_rounded),
            ),
          ]),
          scrollable: true,
          content: Text(message, style: const TextStyle(height: 1.5)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(S.t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: ctx.dangerColor,
                      foregroundColor: Colors.white,
                    )
                  : null,
              child: Text(action),
            ),
          ],
        ),
      ) ==
      true;

  void _status(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _completeLogout({required bool wipe}) async {
    if (_working || !mounted) return;
    setState(() => _working = true);
    try {
      await widget.onLogout(wipe: wipe);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      _status(S.tr('操作失败，请重试'));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _confirmLogout() async {
    if (_working) return;
    final confirmed = await _confirm(
      S.t('item_logout'),
      S.tr('退出后，本机课表、待办、成绩和外观设置会保留。'),
      S.t('confirm_logout'),
      destructive: true,
    );
    if (confirmed) await _completeLogout(wipe: false);
  }

  Future<void> _checkUpdate() async {
    if (_checkingUpdate || _working) return;
    setState(() => _checkingUpdate = true);
    try {
      await AppUpdateService.checkManually(context);
    } catch (_) {
      _status(S.tr('检查更新失败，请稍后重试'));
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _confirmClearCache() async {
    if (_working) return;
    final size = _cacheBytes;
    final confirmed = await _confirm(
      S.t('item_clear_cache'),
      [
        if (size != null && size > 0)
          S.trArgs('可清理约 {size}', {'size': AppCache.format(size)}),
        S.tr('清理临时预览和图片缓存。已下载的资料、账号和课表会保留。'),
      ].join('\n\n'),
      S.t('clear'),
    );
    if (!confirmed || !mounted || _working) return;
    setState(() => _working = true);
    try {
      final freed = await AppCache.clear();
      if (!mounted) return;
      await _refreshStatus();
      _status(freed > 0
          ? S.trArgs('已释放 {size}', {'size': AppCache.format(freed)})
          : S.tr('没有释放磁盘空间'));
    } catch (_) {
      _status(S.tr('操作失败，请重试'));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _openIcp() async {
    final uri = Uri.parse(kIcpUrl);
    if (!await launchUrl(uri)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(S.trArgs('备案号 {n}，可在工信部网站查询', {'n': kIcpNumber}))),
      );
    }
  }

  void _openLegal(String title, String assetPath) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LegalDocPage(title: title, assetPath: assetPath),
      ),
    );
  }

  /// 联系 / 投诉邮箱：2026-11-04（m19335 #7）起内容暂抹，只留占位。
  ///
  /// 为什么不再拼 `mailto:`：`kLegalContactEmail` 现在是空串，拼出来是
  /// `mailto:?subject=…`（收件人空着），系统邮件 App 打开后用户会盯着一个
  /// 没有收件人的编辑框 —— 比「暂未开通」更让人困惑。等正式邮箱定下来，
  /// 把 [kLegalContactEmail] 填回真值、这里恢复 launchUrl 即可。
  Future<void> _contactEmail() async {
    if (kLegalContactEmail.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.tr('联系邮箱暂未开通，可先在「意见反馈」里留言'))),
      );
      return;
    }
    final uri = Uri.parse(
        'mailto:$kLegalContactEmail?subject=${Uri.encodeComponent(S.tr('掌上锡院投诉反馈'))}');
    if (!await launchUrl(uri)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(S.trArgs(
                '无法打开邮件应用，请手动发送至 {email}', {'email': kLegalContactEmail}))),
      );
    }
  }

  Future<void> _confirmClearData() async {
    if (_working) return;
    final confirmed = await _confirm(
      S.t('item_clear_all'),
      S.tr('将退出登录，并删除本机的账号、课表、待办、已下载资料及设置。\n\n'
          '此操作无法撤销，确定继续吗？'),
      S.t('clear'),
      destructive: true,
    );
    if (confirmed) await _completeLogout(wipe: true);
  }
}
