import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_locale.dart';
import '../theme/app_theme.dart';
import 'entry_dialog.dart';

/// 说明跟随实际加载的网页，无需请求安卓发布接口。
/// 发布新说明时修改日期和条目。同一天再次发布时递增末尾序号。
class WebUpdateNotice {
  WebUpdateNotice._();

  static const date = '2026-12-15';
  static const _key = 'web_update_seen_$date-1';
  static bool _presenting = false;

  static const _items = [
    (
      Icons.event_available_outlined,
      '考试安排与提醒',
      '标出时间冲突，刷新后提示新增或调整的考试。导出日历文件，可提前 1 天和 2 小时提醒。'
    ),
    (
      Icons.auto_awesome_outlined,
      '界面全面焕新',
      '首页、课表和服务页换上新布局，应用图标也换成了「锡小鹿」。'
    ),
    (
      Icons.palette_outlined,
      '新增三套界面风格',
      '在「设置 → 界面与显示」试试 Native 原生、Stompbox Gig 和 Even Keel，也可随时切回经典风格。'
    ),
    (
      Icons.map_outlined,
      '3D 校园地图优化',
      '更新了校园建筑模型。查看地图时，静止的画面不再反复计算阴影，减少手机负担。'
    ),
    (
      Icons.fact_check_outlined,
      '新增「一键教评」入口',
      '从「服务」打开奥蓝，在学校网页填写并提交辅导员或班主任测评。'
    ),
    (
      Icons.build_outlined,
      '修复多项问题',
      '登录时检查令牌，失效时尝试自动续期。切换账号后成绩分开保存，流水未加载完会注明。'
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
