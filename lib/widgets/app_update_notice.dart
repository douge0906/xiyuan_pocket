import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_locale.dart';
import '../theme/app_theme.dart';
import 'entry_dialog.dart';

/// 随本地安装包提供，独立于在线版本检查。
/// 每版首次显示一次，日期仅用于展示。
class AppUpdateNotice {
  AppUpdateNotice._();

  static const date = '2026-12-18';
  static const version = '1.2.0';
  static const _key = 'app_update_seen_$version-1';
  static bool _presenting = false;

  static const _items = [
    (
      Icons.palette_outlined,
      '换个喜欢的样子',
      '七套界面风格随心选，Native 可选两种材质。点首页右上角的齿轮，挑选常用卡片。'
    ),
    (Icons.event_available_outlined, '课程安排更灵活', '长按课程就能单次调课或停课，查考试、找空教室也更方便。'),
    (Icons.auto_awesome_outlined, '更多的功能', '新增一键教评、五子棋等服务。'),
    (Icons.map_outlined, '三维校园地图', '搜楼栋、选起终点，查看校内步行路线。不开定位也能手动选点。'),
    (Icons.build_outlined, '修复多项问题', '改进记事本、待办和考试安排，修复学分显示精度问题。'),
  ];

  /// 完成隐私确认后，新装和覆盖安装共用同一条已读记录。
  static Future<void> onStartup(BuildContext context) async {
    if (_presenting) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_key) == true) return;
    } catch (_) {
      // 无法读取偏好时不在每次启动打扰用户，设置中仍可查看。
      return;
    }
    if (!context.mounted) return;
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
          title: S.tr('更新公告'),
          action: S.tr('知道了'),
          onSave: () => Navigator.of(ctx).pop(),
          children: [
            Text('$version  ·  $date',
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
