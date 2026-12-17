import '../../widgets/feature_tip.dart';
import '../../widgets/game_feedback.dart';
import 'package:flutter/material.dart';

import '../../models/gomoku.dart';
import '../../widgets/gomoku_board_view.dart';
import '../../services/app_locale.dart';
import '../../services/gomoku_ai.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/app_card.dart';
import 'gomoku_game_page.dart';
import 'gomoku_online_page.dart';

/// 五子棋入口：单人（人机）与多人联机。
class GomokuPage extends StatelessWidget {
  const GomokuPage({super.key});

  Future<void> _startSinglePlayer(BuildContext context) async {
    var playerSeat = GomokuBoard.black;
    final difficulty = await showDialog<GomokuDifficulty>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: AppTheme.radiusLgAll,
          side: BorderSide(color: ctx.borderColor),
        ),
        title: Row(
          children: [
            Expanded(child: Text(S.tr('选择难度'))),
            IconButton(
              tooltip: S.tr('关闭'),
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ],
        ),
        scrollable: true,
        contentPadding: const EdgeInsets.fromLTRB(
            AppTheme.gapLg, 0, AppTheme.gapLg, AppTheme.gapLg),
        content: StatefulBuilder(
            builder: (ctx, update) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<int>(
                        showSelectedIcon: false,
                        segments: [
                          for (final seat in [
                            GomokuBoard.black,
                            GomokuBoard.white
                          ])
                            ButtonSegment(
                              value: seat,
                              label: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                          width: 14,
                                          height: 14,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: seat == GomokuBoard.black
                                                ? const Color(0xff17191c)
                                                : Colors.white,
                                            border: Border.all(
                                                color: const Color(0xff94969b)),
                                          )),
                                      const SizedBox(width: 6),
                                      Text(S.tr(seat == GomokuBoard.black
                                          ? '执黑先手'
                                          : '执白后手')),
                                    ],
                                  )),
                            ),
                        ],
                        selected: {playerSeat},
                        onSelectionChanged: (selected) =>
                            update(() => playerSeat = selected.single),
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final level in GomokuDifficulty.values)
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: AppTheme.gapSm),
                        title: Text(S.tr(level.label)),
                        subtitle: Text(S.tr(level.description)),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: ctx.textTertiary),
                        onTap: () => Navigator.of(ctx).pop(level),
                      ),
                  ],
                )),
      ),
    );
    if (difficulty == null || !context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
          builder: (_) =>
              GomokuGamePage(difficulty: difficulty, playerSeat: playerSeat)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StyledPageScaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text(S.tr('五子棋')),
        actions: const [FeatureTip(FeatureHelp.gomoku, child: GameFeedback('gomoku'))],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          children: [
            _HeroCard(),
            const SizedBox(height: 16),
            _ModeCard(
              icon: Icons.smart_toy_rounded,
              title: S.tr('单人模式'),
              subtitle: S.tr('和电脑下一局，不需要联网'),
              color: context.actionColor,
              onTap: () => _startSinglePlayer(context),
            ),
            const SizedBox(height: 12),
            _ModeCard(
              icon: Icons.groups_rounded,
              title: S.tr('多人联机'),
              subtitle: S.tr('和好友约战，或加入官方公开房间'),
              color: context.successColor,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const GomokuOnlinePage()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: AppTheme.radiusLg,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          ExcludeSemantics(
            child: SizedBox.square(
              dimension: 92,
              child: GomokuBoardView(
                enabled: false,
                board: GomokuBoard.fromMoves(7, const [
                  GomokuMove(2, 2, 1),
                  GomokuMove(2, 3, 2),
                  GomokuMove(3, 3, 1),
                  GomokuMove(4, 2, 2),
                  GomokuMove(4, 4, 1),
                  GomokuMove(4, 3, 2),
                  GomokuMove(5, 5, 1),
                  GomokuMove(1, 2, 2),
                  GomokuMove(1, 1, 1),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  S.tr('黑棋先行'),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: context.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  S.tr('横、竖、斜任意方向先连成五子获胜。'),
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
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

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: AppTheme.radiusLg,
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  ),
                  child: Icon(icon, color: color, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: context.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: context.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: context.textTertiary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
