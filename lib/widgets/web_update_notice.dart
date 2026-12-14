import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_locale.dart';
import '../theme/app_theme.dart';
import 'entry_dialog.dart';

/// 说明跟随实际加载的网页，无需请求安卓发布接口。
/// 发布新说明时修改日期和条目。同一天再次发布时递增末尾序号。
class WebUpdateNotice {
  WebUpdateNotice._();

  static const date = '2026-12-14';
  static const _key = 'web_update_seen_$date-2';
  static bool _presenting = false;

  static const _items = [
    (
      Icons.account_balance_wallet_outlined,
      '一卡通余额和流水',
      '在一卡通详情页点「手动更新」一起查余额和流水。点「查看更多」每次取一页，关闭查询页后可重试。'
    ),
    (Icons.calendar_month_outlined, '课表样式', '原来的「方案三」更名为 wakeup，已选的配色和布局保持不变。'),
    (Icons.cloud_outlined, '校园天气', '首页精简为可点开的来源名称，逐时估算和备用预报会单独标明。'),
    (Icons.pets_outlined, '探头鹿图标', '欢迎页和首页图标预览已换成紫色探头鹿。'),
    (
      Icons.lock_outline_rounded,
      '登录与账号',
      '网页在前台会自动续期。登录时默认在此浏览器记住密码，共用设备请取消勾选。'
    ),
  ];

  /// 新用户刚完成引导，直接进入登录页。已有用户仅在首次看到这版说明时自动弹出。
  static Future<void> onStartup(BuildContext context,
      {required bool returning}) async {
    if (_presenting) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_key) == true) return;
    } catch (_) {
      // 浏览器限制存储时不在每次启动打扰用户，设置中仍可查看。
      return;
    }
    if (!context.mounted) return;
    if (!returning) {
      await _markSeen();
      return;
    }
    if (ModalRoute.of(context)?.isCurrent != true) return;
    await show(context);
  }

  static Future<void> _markSeen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, true);
    } catch (_) {
      // 存储失败不影响关闭弹窗和继续使用。
    }
  }

  /// 设置中的入口不受已读标记限制。
  static Future<void> show(BuildContext context) async {
    if (_presenting) return;
    _presenting = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => EntryDialog(
          title: S.tr('网页版已更新'),
          action: S.tr('知道了'),
          onSave: () => Navigator.of(ctx).pop(),
          children: [
            Text('$date  ·  ${S.tr('更新已生效，无需安装')}',
                style: TextStyle(
                    fontSize: AppTheme.fontSmall, color: ctx.textSecondary)),
            for (final (icon, title, detail) in _items)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 21, color: ctx.actionColor),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(S.tr(title),
                            style: TextStyle(
                                color: ctx.textPrimary,
                                fontWeight: FontWeight.w600,
                                fontSize: AppTheme.fontBody)),
                        const SizedBox(height: 3),
                        Text(S.tr(detail),
                            style: TextStyle(
                                color: ctx.textSecondary,
                                height: 1.45,
                                fontSize: AppTheme.fontSmall)),
                      ],
                    )),
                  ],
                ),
              ),
          ],
        ),
      );
      await _markSeen();
    } finally {
      _presenting = false;
    }
  }
}
