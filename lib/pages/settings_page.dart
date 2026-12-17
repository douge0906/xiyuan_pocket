import 'course/move_mode.dart';
import '../widgets/feature_tip.dart';
import 'local_data_page.dart';
import '../services/settings_index.dart';
import '../widgets/game_feedback.dart';
import 'message/inbox_settings.dart';
import 'layout_management_page.dart';
import 'weather_page.dart';
import 'brief_settings_page.dart';
import 'tools/course_table_settings_page.dart';
import 'message_settings_page.dart';
import 'home_layout_settings_page.dart';
import 'todo_manager_page.dart';
import 'sync_settings_page.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'contributors_page.dart';
import 'display_settings_page.dart';
import 'general_settings_page.dart';
import 'legal_doc_page.dart';
import '../services/nav_prefs.dart';
// v1.0.9：通知提醒与课程提醒两个页面已合并为一个（用户需求 #9：
// 「通知提醒和课程提醒合并」）。旧的两个页面仍留在仓库里但不再有
// 任何入口 —— 合并页 notification_reminder_page.dart 覆盖了它们
// 的全部能力，且把「权限在哪」和「开关在哪」放在同一屏。
import 'notification_reminder_page.dart';
import 'widget_hub_page.dart';

import '../widgets/style_chrome.dart';
import '../services/app_locale.dart';
import '../services/app_update_service.dart';
import '../services/control_service.dart';
import '../services/legal_consent.dart';
import '../theme/app_theme.dart';
import '../widgets/settings_rows.dart';
import '../widgets/web_update_notice.dart';
import 'feedback_dialog.dart';

/// 应用全局设置，账号操作与帮助入口独立保留。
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
  String _query = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Widget> _matches() {
    final links = <String, Widget>{
      '应用背景 · 主题色与手绘背景': const DisplaySettingsPage(locate: true),
      '日间背景': const DisplaySettingsPage(locate: true, night: false),
      '夜间背景': const DisplaySettingsPage(locate: true, night: true),
      '界面风格 · 外观与深色模式': const DisplaySettingsPage(),
      '课表背景 · 课程样式': const CourseTableSettingsPage.appearance(),
      '首页 · 布局管理': const HomeLayoutSettingsPage(),
      if (!kIsWeb) '上课提醒 · 课程通知': const NotificationReminderPage(),
      '待办提醒 · 默认时间': const TodoPreferencesPage(),
      '成绩更新提醒': const BriefSettingsPage(),
      '考试提醒 · 倒计时': const BriefSettingsPage(),
      '学习通作业提醒': const BriefSettingsPage(),
      '电费提醒 · 一卡通余额': const BriefSettingsPage(group: '校园生活'),
      '锡小鹿提醒 · 消息免打扰': const BriefSettingsPage(group: '显示'),
      '天气提醒': const WeatherPage(),
      '消息设置 · 订阅与关键词': const MessageSettingsPage(),
      '数据同步 · 自动更新与重试': const SyncSettingsPage(),
      '使用技巧': const UsageTipsPage(),
      '本机数据与备份': const LocalDataPage(),
    };
    final actions = <String, VoidCallback>{
      for (final e in links.entries) e.key: () => _push(e.value),
      S.t('set_language'): () => GeneralSettingsPage.selectLanguage(context),
      S.t('set_font'): () => GeneralSettingsPage.selectFont(context),
      '五子棋 · 游戏反馈': () => GameFeedback.open(context, 'gomoku'),
      '斗地主 · 游戏反馈': () => GameFeedback.open(context, 'ddz'),
      '调课方式': () => chooseMoveMode(context,settings:true),
      '通用设置': _openGeneral,
      '字号与文字大小': _openGeneral,
      '触感与动效': _openGeneral,
      '清理缓存与本机数据': _openGeneral,
      '导航栏与布局管理': () => _push(const LayoutManagementPage()),
      '模式选择': _selectMode,
      '阅读与栏目': () => _push(const InboxSettings()),
      '隐私政策': () =>
          _openLegal(S.t('item_privacy'), 'assets/legal/privacy_policy.md'),
      '个人信息收集清单': () =>
          _openLegal(S.tr('个人信息收集清单'), 'assets/legal/data_and_permissions.md'),
      '用户协议': () =>
          _openLegal(S.t('item_terms'), 'assets/legal/user_agreement.md'),
      '意见反馈': () => showFeedbackDialog(context),
      if (kLegalContactEmail.isNotEmpty) '联系我们': _contactEmail,
      '贡献者': () => _push(const ContributorsPage()),
      if (kIsWeb) ...{
        S.t('item_refresh_token'): _refreshDeviceToken,
        '网页版更新说明': () => WebUpdateNotice.show(context),
        '重新加载页面': _checkUpdate,
        '添加到主屏幕与浏览器帮助': _browserHelp,
      } else
        '检查更新': _checkUpdate,
      if (widget.signedIn) '退出登录': _confirmLogout,
    };
    final aliases = <String, String>{
      S.t('set_language'): '语言 语种 中文 英语 英文 language english',
      S.t('set_font'): '字体 字型 系统默认 楷体 宋体 font',
      for (final name in ['五子棋 · 游戏反馈', '斗地主 · 游戏反馈'])
        name: '游戏音效 声音 试听 音量 振动 震动 动画 小游戏 背景音乐 BGM 关闭音乐',
      '使用技巧': '新手教程 引导 帮助 操作指南 长按提示 使用提示卡',
      '本机数据与备份': '回收站 草稿箱 记事本 笔记迁移 笔记备份 课表备份 导入 导出 恢复 手动待办',
      '字号与文字大小': '字体大小 放大 缩放 字号大小 text size',
      '触感与动效': '振动强度 震动 动效强度 动画 触觉 反馈 减少动态效果',
      '清理缓存与本机数据': '存储 清空 清除数据 清除缓存 重置 空间',
      '导航栏与布局管理': '底部导航 tab 标签栏 排序 侧边磁吸 灵动条 导航岛',
      '模式选择': '极简模式 普通模式 精简',
      '界面风格 · 外观与深色模式': '界面与显示 暗色 黑夜 主题 经典 Native 原生 stompbox gig even keel bisque drip stub club lilac bento 液态铬 液态玻璃 材质 chrome glass 粗陶 票根 丁香便当 UI',
      '应用背景 · 主题色与手绘背景': '壁纸 背景图 渐变 颜色 自定义',
      '课表背景 · 课程样式': '课程表 课程背景 透明度 行高 配色 wakeup 周次 调课方式 可视化调课 表单调课',
      '首页 · 布局管理': '首页个性化 首页设置 首页卡片 首页排序',
      '阅读与栏目': '消息通知 正文字号 收藏 置顶 未读 关键词关注 屏蔽 每日汇总 排序',
      '消息设置 · 订阅与关键词': '消息中心 每日消息 同步条数 自动刷新 列表样式',
      '锡小鹿提醒 · 消息免打扰': '勿扰 静音 隐藏 个人简报 稍后提醒 延后 今日提醒',
      '成绩更新提醒': '分数 成绩变化 查分',
      '电费提醒 · 一卡通余额': '低余额 电量 余额不足 校园卡 宿舍',
      '数据同步 · 自动更新与重试': '登录同步 启动同步 wifi wi-fi 网络 间隔 同步失败',
      '检查更新': '版本 升级 关于',
      '网页版更新说明': '版本 升级 关于 检查更新 更新内容 更新公告',
      '添加到主屏幕与浏览器帮助': '安装 Safari iPhone 桌面 快捷方式 浏览器下载',
      S.t('item_refresh_token'): '刷新登录令牌 token 登录失效 换机 设备令牌',
      '意见反馈': '建议 bug 问题',
      '退出登录': '注销 登出 账号',
    };
    final results = SettingsIndex.find(_query, actions.keys, aliases);
    if (results.isEmpty) {
      return [
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 36),
            child: Column(children: [
              Icon(Icons.search_off_rounded,
                  size: 36, color: context.textTertiary),
              const SizedBox(height: 12),
              const Text('未找到相关设置'),
              TextButton(
                  onPressed: () {
                    _search.clear();
                    setState(() => _query = '');
                  },
                  child: const Text('查看全部设置'))
            ]))
      ];
    }
    return [
      SettingsSectionLabel('找到 ${results.length} 项'),
      SettingsCard(
          children: settingsWithDividers(context, [
        for (final name in results)
          SettingsEntryRow(
              icon: name == S.t('set_language')
                  ? Icons.translate_rounded
                  : name == S.t('set_font')
                      ? Icons.font_download_outlined
                      : name.contains('提醒')
                          ? Icons.notifications_none_rounded
                          : name.contains('背景')
                              ? Icons.wallpaper_outlined
                              : Icons.tune_rounded,
              title: name,
              onTap: () {
                FocusScope.of(context).unfocus();
                actions[name]!();
              }),
      ]))
    ];
  }

  /// 版本号。
  String _version = '';
  bool _working = false;
  bool _checkingUpdate = false;

  Future<void> _selectMode() async {
    final minimal = NavPrefs.preset == NavPreset.minimal;
    final choice = await chooseSetting<bool>(
      context,
      title: S.tr('模式选择'),
      current: minimal,
      options: [(false, S.tr('普通模式')), (true, S.tr('极简模式'))],
    );
    if (!mounted || choice == null || choice == minimal) return;
    if (choice) {
      await NavPrefs.applyPreset(NavPreset.minimal);
    } else {
      await NavPrefs.leaveMinimal();
    }
  }

  Future<void> _openGeneral() async {
    final wiped = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) =>
          GeneralSettingsPage(onClearData: () => widget.onLogout(wipe: true)),
    ));
    if (mounted && wiped == true) Navigator.of(context).pop();
  }

  @override
  void initState() {
    super.initState();
    _refreshStatus();
  }

  Future<void> _refreshStatus() async {
    String version = '';
    try {
      version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _version = version;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_working,
      child: StyledPageScaffold(
          appBar: AppBar(
            title: Text(S.t('set_title'),
                style: const TextStyle(
                    fontSize: AppTheme.fontTitle, fontWeight: FontWeight.w600)),
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            scrolledUnderElevation: 0,
          ),
          // 🔴 SafeArea 必须加：底部的备案号和退出操作在 Android 15（targetSdk 35）
          // 强制 edge-to-edge 后会被系统导航条压住 —— 那是合规硬伤。
          body: SafeArea(
            top: false,
            child: IgnorePointer(
              ignoring: _working,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                children: [
                  if (_working) const LinearProgressIndicator(),
                  TextField(
                      controller: _search,
                      onChanged: (v) =>
                          setState(() => _query = v.trim().toLowerCase()),
                      decoration: InputDecoration(
                          hintText: '搜索设置',
                          filled: true,
                          fillColor: context.cardColor,
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    _search.clear();
                                    setState(() => _query = '');
                                  }))),
                  if (_query.isNotEmpty)
                    ..._matches()
                  else ...[
                    const SizedBox(height: 8),
                    SettingsSectionLabel(S.t('sec_function')),
                    SettingsCard(
                      children: settingsWithDividers(context, [
                        if (!kIsWeb)
                          SettingsEntryRow(
                            icon: Icons.notifications_active_outlined,
                            title: S.t('item_notifications'),
                            onTap: () =>
                                _push(const NotificationReminderPage()),
                          ),
                        ValueListenableBuilder<NavLayout>(
                          valueListenable: NavPrefs.notifier,
                          builder: (context, _, __) => SettingsEntryRow(
                            icon: Icons.view_compact_outlined,
                            title: S.tr('模式选择'),
                            value: NavPrefs.preset == NavPreset.minimal
                                ? S.tr('极简模式')
                                : S.tr('普通模式'),
                            onTap: _selectMode,
                          ),
                        ),
                        ValueListenableBuilder<AppDesignStyle>(
                          valueListenable: AppTheme.styleNotifier,
                          builder: (context, style, _) => SettingsEntryRow(
                            icon: Icons.palette_outlined,
                            title: S.t('sec_display'),
                            value: AppLocale.current == AppLanguage.en
                                ? style.englishLabel
                                : style.label,
                            onTap: () => _push(const DisplaySettingsPage()),
                          ),
                        ),
                        if (kIsWeb)
                          SettingsEntryRow(
                            icon: Icons.sync_lock_rounded,
                            title: S.t('item_refresh_token'),
                            onTap: _refreshDeviceToken,
                          )
                        else
                          SettingsEntryRow(
                            icon: Icons.widgets_outlined,
                            title: S.tr('桌面与小组件'),
                            onTap: () => _push(const WidgetHubPage()),
                          ),
                        SettingsEntryRow(
                          icon: Icons.tune_rounded,
                          title: S.t('sec_general'),
                          onTap: _openGeneral,
                        ),
                        SettingsEntryRow(
                          icon: Icons.notifications_none_rounded,
                          title: '锡小鹿提醒',
                          onTap: () => _push(const BriefSettingsPage()),
                        ),
                        SettingsEntryRow(
                          icon: Icons.sync_rounded,
                          title: '数据同步',
                          onTap: () => _push(const SyncSettingsPage()),
                        ),
                      ]),
                    ),
                    SettingsSectionLabel(S.tr('隐私与协议')),
                    SettingsCard(
                        children: settingsWithDividers(context, [
                      SettingsEntryRow(
                        icon: Icons.privacy_tip_outlined,
                        title: S.t('item_privacy'),
                        onTap: () => _openLegal(S.t('item_privacy'),
                            'assets/legal/privacy_policy.md'),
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
                        onTap: () => _openLegal(S.t('item_terms'),
                            'assets/legal/user_agreement.md'),
                      ),
                    ])),
                    // ==================== 帮助与反馈 ====================
                    SettingsSectionLabel(S.t('sec_help')),
                    SettingsCard(
                      children: settingsWithDividers(context, [
                        if (kIsWeb)
                          SettingsEntryRow(
                            icon: Icons.new_releases_outlined,
                            title: S.tr('网页版更新说明'),
                            value: WebUpdateNotice.date,
                            onTap: () => WebUpdateNotice.show(context),
                          ),
                        if (kIsWeb)
                          SettingsEntryRow(
                            icon: Icons.add_to_home_screen_rounded,
                            title: '添加到主屏幕与浏览器帮助',
                            onTap: _browserHelp,
                          ),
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
                          icon: kIsWeb
                              ? Icons.refresh_rounded
                              : Icons.system_update_outlined,
                          title: kIsWeb ? '重新加载页面' : S.t('item_check_update'),
                          value: _checkingUpdate
                              ? S.tr('正在检查…')
                              : _version.isEmpty
                                  ? null
                                  : 'v$_version',
                          onTap:
                              _checkingUpdate || _working ? null : _checkUpdate,
                        ),
                      ]),
                    ),

                    const SizedBox(height: 16),
                    // 版本号 + 备案号合并成一行：两个都是「看着但不用点」的信息，
                    // 分两行放就是多一行噪音。
                    InkWell(
                      onTap: _openIcp,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: 6, horizontal: 8),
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
                    if (widget.signedIn) ...[
                      const SizedBox(height: 20),
                      SettingsCard(children: [
                        InkWell(
                          onTap: _working ? null : _confirmLogout,
                          child: Padding(
                            padding: const EdgeInsets.all(15),
                            child: Center(
                                child: Text(S.t('item_logout'),
                                    style: TextStyle(
                                        fontSize: AppTheme.fontBody,
                                        fontWeight: FontWeight.w600,
                                        color: context.dangerColor))),
                          ),
                        ),
                      ]),
                    ],
                  ],
                ],
              ),
            ),
          )),
    );
  }

  void _push(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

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
    final confirmed = await confirmSetting(
      context,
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

  Future<void> _browserHelp() => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(children: [
            const Expanded(child: Text('网页版使用帮助')),
            IconButton(
                tooltip: '关闭',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(ctx)),
          ]),
          content: const SingleChildScrollView(
            child: Text(
              '添加到主屏幕\n在 iPhone 或 iPad 上用 Safari 打开掌上锡院，点「分享」，选择「添加到主屏幕」。其他浏览器可在菜单中查找安装或添加快捷方式。\n\n'
              '查询和充值\n在详情页点「手动更新」。如无法打开学校页面，请检查浏览器弹窗设置。付款后返回核对余额和明细，避免重复付款。\n\n'
              '文件和数据\n在浏览器下载列表或「文件」中查找下载的资料。课表和自选背景保存在此浏览器。清除网站数据前，请先导出课表方案。导出不包含个人背景照片。',
              style: TextStyle(fontSize: AppTheme.fontBody, height: 1.55),
            ),
          ),
        ),
      );

  /// 网页版专用：换设备 / 旧设备被归档会让设备令牌失效，
  /// 这里重新登记一次换新令牌，不用重新登录统一认证。
  Future<void> _refreshDeviceToken() async {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(S.t('refresh_token_running'))));
    final ok = await ControlService.reRegisterDevice();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(
            ok != null ? S.t('refresh_token_ok') : S.t('refresh_token_failed')),
      ));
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
}
