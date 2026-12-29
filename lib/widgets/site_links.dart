import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../theme/app_theme.dart';

/// 外部站点快捷入口（成绩页 / 考试页共用，v2.4.7）。
///

/// 教务系统登录页 —— 「与 App 查询等价的另一种方式」。
/// 注意：必须用这个完整登录页地址；只写站点根 `https://jwgl.cwxu.edu.cn/`
/// 在浏览器里打不开（正方教务不会自动跳登录）。
const String kJwglLoginUrl =
    'https://jwgl.cwxu.edu.cn/jwglxt/xtgl/login_slogin.html';

/// 全国大学英语四、六级考试
const String kCetUrl = 'https://cet.neea.edu.cn/';

/// 全国计算机等级考试
const String kNcreUrl = 'https://ncre.neea.edu.cn/';

/// 两个入口在窄屏大字时分行，仍保留完整名称和点击区域。
class SiteLinksRow extends StatelessWidget {
  final Future<void> Function(String url) onOpen;

  const SiteLinksRow({super.key, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.grey.shade300 : const Color(0xFF4B5563);
    final side =
        isDark ? const Color(0xFF3A3A3A) : const Color(0xFFD1D5DB);

    Widget btn(IconData icon, String label, String url) => ConstrainedBox(
          constraints: BoxConstraints(minHeight: t.isAiry ? 48 : 42),
          child: OutlinedButton.icon(
            onPressed: () => onOpen(url),
            icon: Icon(icon, size: 17),
            label: Text(S.tr(label),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: AppTheme.fontBody, fontWeight: FontWeight.w600)),
            style: OutlinedButton.styleFrom(
              foregroundColor: t.isAiry ? t.inkSecondary : fg,
              side: BorderSide(color: t.isAiry ? t.hairline : side),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm)),
            ),
          ),
        );
    final cet = btn(Icons.record_voice_over_rounded, '四六级查询', kCetUrl);
    final ncre = btn(Icons.computer_rounded, '计算机等级', kNcreUrl);
    return LayoutBuilder(builder: (context, box) {
      final font = MediaQuery.textScalerOf(context).scale(AppTheme.fontBody);
      if (box.maxWidth < font * 6 * 2 + 96) {
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [cet, const SizedBox(height: 8), ncre]);
      }
      return Row(children: [
        Expanded(child: cet),
        const SizedBox(width: 10),
        Expanded(child: ncre),
      ]);
    });
  }
}
