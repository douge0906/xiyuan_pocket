import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_locale.dart';
import '../theme/app_theme.dart';
import 'entry_dialog.dart';

/// 说明跟随实际加载的网页，无需请求安卓发布接口。
/// 发布新说明时修改日期和条目。同一天再次发布时递增末尾序号。
class WebUpdateNotice {
  WebUpdateNotice._();

  static const date = '2026-12-17';
  static const _key = 'web_update_seen_$date-2';
  static bool _presenting = false;

  static const _items = [
    (
      Icons.palette_outlined,
      '换个喜欢的样子',
      '七套界面风格随心选，Native 可选两种材质。点首页右上角的齿轮，挑选常用卡片。'
    ),
    (Icons.event_available_outlined, '课程安排更灵活', '长按课程就能单次调课或停课，查考试、找空教室也更方便。'),
    (Icons.auto_awesome_outlined, '更多的功能', '新增一键教评入口、五子棋等服务。网页版教评在学校原站完成。'),
    (Icons.build_outlined, '修复多项问题', '优化了学分显示、页面布局和使用引导。'),
  ];

  /// 完成隐私确认后，新装和覆盖安装共用同一条已读记录。
  static Future<void> onStartup(BuildContext context) async {
    if (_presenting) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_key) == true) return;
    } catch (_) {
      // 浏览器限制存储时不在每次启动打扰用户，设置中仍可查看。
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
