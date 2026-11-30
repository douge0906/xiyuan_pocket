import 'package:flutter/foundation.dart';

/// 邀请福利的一条。
///
/// 2026-11-30：福利本身不再写死在 UI 里 —— 服务端 `content/invite.json`
/// 可以整份替换（`banner` 一句话 + `perks` 列表），App 只负责展示。
/// 这样加一条福利、改一句文案都不需要重新发版。
@immutable
class InvitePerk {
  const InvitePerk({required this.title, this.detail = ''});

  final String title;
  final String detail;

  factory InvitePerk.fromJson(Map<String, dynamic> json) {
    final title = (json['title'] ?? '').toString().trim();
    // 标题空掉的那条直接丢，不显示一张只有正文的卡。
    if (title.isEmpty) return const InvitePerk(title: '');
    return InvitePerk(
      title: title,
      detail: (json['detail'] ?? '').toString().trim(),
    );
  }

  Map<String, dynamic> toJson() => {'title': title, 'detail': detail};

  /// 服务端没配 / 拉不到配置时的兜底。
  ///
  /// 这三条必须与线上实际执行的规则一致：额度 +10 次（`RESOURCE_INVITE_BONUS`）、
  /// SVIP 里程碑（人工发放）、网课代做（人工，无上限）。
  static const List<InvitePerk> fallback = <InvitePerk>[
    InvitePerk(
      title: '每位新同学，每日下载额度 +10 次',
      detail: '对方填你的邀请码并完成绑定就生效，第二天零点重新计算。',
    ),
    InvitePerk(
      title: '累计 10 位，1 个月 QQ SVIP',
      detail: '名额有限，先到先得。达标后在邀请页看到提示，联系开发者领取。',
    ),
    InvitePerk(
      title: '每拉 1 位，可免费帮做 2 门网课',
      detail: '没有上限：拉 5 位就是 10 门。需要提供课程平台与账号，由开发者人工处理。',
    ),
  ];

  static const String fallbackBanner = '累计邀请 10 位新同学，可获 1 个月 QQ SVIP，先到先得';

  /// 解析服务端返回的 `perks`；空列表或格式不对时退回 [fallback]。
  ///
  /// 注意：**服务端返回空列表是合法配置**（活动暂停时清空福利），
  /// 所以只有「压根没这个字段」才用兜底，显式空列表就是空。
  static List<InvitePerk> listFrom(Object? raw) {
    if (raw is! List) return fallback;
    final out = <InvitePerk>[];
    for (final item in raw) {
      if (item is Map) {
        final perk = InvitePerk.fromJson(Map<String, dynamic>.from(item));
        if (perk.title.isNotEmpty) out.add(perk);
      }
      if (out.length >= 12) break;
    }
    return out;
  }
}
