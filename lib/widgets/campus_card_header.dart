import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'deer_art.dart';

/// 文字决定最小高度。窄屏或放大字体时缩小插图，操作区可移到整行。
class CampusCardHeader extends StatelessWidget {
  const CampusCardHeader({
    super.key,
    required this.scene,
    required this.child,
    this.actions,
  });

  final CampusScene scene;
  final Widget child;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final accent = switch (scene) {
      CampusScene.tasks => const Color(0xFFFFA594),
      CampusScene.textbooks => const Color(0xFFFFBE78),
      CampusScene.calendar => const Color(0xFF63CEC0),
      CampusScene.study => const Color(0xFFFFBD80),
      CampusScene.classroom => const Color(0xFF55D7C5),
      CampusScene.card => const Color(0xFF31C5A0),
      CampusScene.grades => const Color(0xFFFFAF59),
      CampusScene.electricity => const Color(0xFFFFCA54),
      _ => const Color(0xFF9868FE),
    };
    final t = context.tokens;
    final dark = context.isDark;
    // 保留成绩的暖杏色和校园卡的薄荷色，以浅紫过渡到场景插画。
    final airyEnd = scene == CampusScene.profile
        ? t.heroGlow
        : Color.alphaBlend(
            accent.withValues(alpha: dark ? .16 : .19), t.surface);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: t.isAiry
              ? [t.heroFill, airyEnd]
              : [
                  accent.withValues(alpha: dark ? .09 : .045),
                  accent.withValues(alpha: dark ? .27 : .22),
                ],
        ),
      ),
      child: LayoutBuilder(builder: (context, box) {
        final narrow = box.maxWidth < 310 ||
            MediaQuery.textScalerOf(context).scale(AppTheme.fontBody) > 17;
        final width = (box.maxWidth * (narrow ? .36 : .45)).clamp(0.0, 182.0);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      child,
                      if (actions != null && !narrow) ...[
                        const SizedBox(height: 8),
                        actions!,
                      ],
                    ],
                  ),
                ),
                CampusDeer(scene, width: width),
              ]),
              if (narrow && actions != null) ...[
                const SizedBox(height: 6),
                actions!,
              ],
            ],
          ),
        );
      }),
    );
  }
}
