import 'package:flutter/material.dart';

import '../../models/invite_perk.dart';
import '../../services/app_locale.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';

/// 邀请福利详情页（2026-11-30 用户要求：小标题尾部一个「?」，点开看全）。
///
/// 内容全部来自服务端 `content/invite.json` 的 `perks`，本地只留一份兜底。
/// 这里不做「领取」按钮：三条福利里两条是人工发放，做成按钮反而制造
/// 「点了没反应」的失望。
class InvitePerksPage extends StatelessWidget {
  const InvitePerksPage({super.key, required this.perks, this.contact = ''});

  final List<InvitePerk> perks;
  final String contact;

  @override
  Widget build(BuildContext context) {
    final list = perks.isEmpty ? InvitePerk.fallback : perks;
    return StyledPageScaffold(
      appBar: AppBar(
        title: Text(S.tr('邀请福利')),
        leading: IconButton(
          tooltip: S.tr('返回'),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          Text(
            S.tr('拉新不是任务，是顺手'),
            style: TextStyle(
              fontSize: AppTheme.fontTitle,
              fontWeight: FontWeight.w700,
              color: context.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            S.tr('下面的规则全部由服务端下发，改规则不用重新装 App。'),
            style: TextStyle(
              fontSize: AppTheme.fontSmall,
              height: 1.5,
              color: context.textTertiary,
            ),
          ),
          const SizedBox(height: 14),
          for (var i = 0; i < list.length; i++) ...[
            _PerkCard(index: i + 1, perk: list[i]),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
            decoration: BoxDecoration(
              color: context.subtleFill,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  S.tr('怎么领取'),
                  style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    fontWeight: FontWeight.w700,
                    color: context.textPrimary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  contact.isEmpty
                      ? S.tr('额度类福利自动到账，不用找谁；QQ SVIP 与网课代做需要人工处理，在「设置 → 意见反馈」留言即可。')
                      : S.trArgs('额度类福利自动到账；QQ SVIP 与网课代做请通过 {contact} 联系开发者。', {'contact': contact}),
                  style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    height: 1.55,
                    color: context.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PerkCard extends StatelessWidget {
  const _PerkCard({required this.index, required this.perk});

  final int index;
  final InvitePerk perk;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: context.borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.actionColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            ),
            child: Text(
              '$index',
              style: TextStyle(
                fontSize: AppTheme.fontCaption,
                fontWeight: FontWeight.w700,
                color: context.actionColor,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  perk.title,
                  style: TextStyle(
                    fontSize: AppTheme.fontBody,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                    color: context.textPrimary,
                  ),
                ),
                if (perk.detail.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    perk.detail,
                    style: TextStyle(
                      fontSize: AppTheme.fontSmall,
                      height: 1.55,
                      color: context.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
