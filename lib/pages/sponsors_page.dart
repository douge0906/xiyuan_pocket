import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../theme/app_theme.dart';
import '../widgets/action_panel.dart';
import '../widgets/app_card.dart';
import '../widgets/deer_state.dart';
import '../widgets/style_chrome.dart';
import 'contributors_page.dart';

/// 赞赏码随包发布。控制台只能提供名单，不能替换图片或发起收款。
class SponsorsPage extends StatelessWidget {
  const SponsorsPage({super.key});

  static const image = 'assets/sponsors/wechat_reward.png';

  @override
  Widget build(BuildContext context) => ContributorsPage.sponsors(
        supportButton: FilledButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const SupportPage()),
          ),
          iconAlignment: IconAlignment.end,
          icon: const Icon(Icons.favorite_border_rounded, size: 19),
          label: Text(S.tr('赞助一下')),
          style: FilledButton.styleFrom(
            minimumSize: const Size(152, 48),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontSize: AppTheme.fontBody, fontWeight: FontWeight.w600),
          ),
        ),
      );
}

class SupportPage extends StatelessWidget {
  const SupportPage({super.key});

  Widget _use(BuildContext context, IconData icon, String title) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icon, size: 20, color: context.actionColor),
          const SizedBox(width: 12),
          Expanded(
              child: Text(S.tr(title),
                  style: TextStyle(
                      fontSize: AppTheme.fontBody,
                      color: context.textPrimary,
                      height: 1.5))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final hint = TextStyle(
      color: context.textSecondary,
      fontSize: AppTheme.fontSmall,
      height: 1.6,
    );
    final body = TextStyle(
        color: context.textPrimary, fontSize: AppTheme.fontBody, height: 1.75);
    final heading = TextStyle(
        color: context.textPrimary,
        fontSize: AppTheme.fontTitle,
        fontWeight: FontWeight.w600);
    return StyledPageScaffold(
      appBar: AppBar(
        title: Text(S.tr('支持掌上锡院'),
            style: const TextStyle(
                fontSize: AppTheme.fontTitle, fontWeight: FontWeight.w600)),
        backgroundColor: context.styledBarColor,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 26),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: DeerHug()),
                    const SizedBox(height: 12),
                    Text(S.tr('感谢你的喜欢'),
                        textAlign: TextAlign.center,
                        style: heading.copyWith(fontSize: 20)),
                    const SizedBox(height: 22),
                    Text(S.tr('掌上锡院由在校学生独立开发和维护，希望能让大家的校园生活更加方便。'),
                        style: body),
                    const SizedBox(height: 12),
                    Text(S.tr('如果它恰好帮到了你，也可以请开发者喝一杯奶茶，支持项目继续运行。'), style: body),
                    const SizedBox(height: 22),
                    AppCard(
                      radius: AppTheme.radiusLg,
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
                      child: Column(children: [
                        Text(S.tr('赞助将用于'),
                            textAlign: TextAlign.center, style: heading),
                        const SizedBox(height: 10),
                        _use(context, Icons.cloud_outlined, '服务器及带宽费用'),
                        _use(context, Icons.language_rounded, '域名及相关服务费用'),
                        _use(context, Icons.favorite_border_rounded,
                            '产品开发与日常维护'),
                      ]),
                    ),
                    const SizedBox(height: 26),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const Icon(Icons.favorite_border_rounded, size: 19),
                      const SizedBox(width: 8),
                      Flexible(child: Text(S.tr('自愿支持'), style: heading)),
                    ]),
                    const SizedBox(height: 10),
                    Text(S.tr('量力而行，学生党无需勉强。'),
                        textAlign: TextAlign.center, style: hint),
                    Text(S.tr('是否赞助均不影响任何功能。'),
                        textAlign: TextAlign.center, style: hint),
                    const SizedBox(height: 16),
                    Center(
                        child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 288),
                      child: InkWell(
                        onTap: () => _enlarge(context),
                        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                        child: ClipRRect(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusMd),
                          child: AspectRatio(
                            aspectRatio: 1,
                            child: Image.asset(SponsorsPage.image,
                                semanticLabel: S.tr('微信赞赏码')),
                          ),
                        ),
                      ),
                    )),
                    Center(
                        child: TextButton.icon(
                      onPressed: () => _enlarge(context),
                      icon: const Icon(Icons.zoom_in_rounded, size: 20),
                      label: Text(S.tr('放大赞赏码')),
                    )),
                    Text(S.tr('截图后，用微信「扫一扫」从相册识别。'),
                        textAlign: TextAlign.center, style: hint),
                    const SizedBox(height: 8),
                    Text(S.tr('想公开昵称请备注「上榜：昵称」，开发者核对后手动添加。默认匿名，不公开金额。'),
                        textAlign: TextAlign.center, style: hint),
                  ]),
            ),
          ),
        ),
      ),
    );
  }

  void _enlarge(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => ActionPanel(
        title: S.tr('微信赞赏码'),
        child: LayoutBuilder(
          builder: (_, bounds) => _RewardZoom(
            key: ValueKey(bounds.maxWidth),
            size: bounds.maxWidth,
          ),
        ),
      ),
    );
  }
}

/// 原图的码位于上半部。先放大到包含白边和完整码区的视野，允许缩回原图。
class _RewardZoom extends StatefulWidget {
  const _RewardZoom({required super.key, required this.size});
  final double size;

  @override
  State<_RewardZoom> createState() => _RewardZoomState();
}

class _RewardZoomState extends State<_RewardZoom> {
  late final _controller = TransformationController(
    Matrix4.identity()
      ..translate(-widget.size * .5, -widget.size * .23)
      ..scale(2.0),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: widget.size,
      child: InteractiveViewer(
        transformationController: _controller,
        child: Image.asset(SponsorsPage.image, semanticLabel: S.tr('微信赞赏码')),
      ),
    );
  }
}
