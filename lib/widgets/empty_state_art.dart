import 'package:flutter/material.dart';

import '../services/ui_prefs.dart';
import '../theme/app_theme.dart';
import 'deer_art.dart';

export 'deer_art.dart' show EmptyArtVariant;

/// 每次切换场景时只做一次轻微入场，结束后停止重绘。
class EmptyArt extends StatelessWidget {
  const EmptyArt(
      {super.key, required this.variant, required this.color, this.size = 96});

  final EmptyArtVariant variant;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final art = DeerArt(variant, size: size, color: color);
    if (UiPrefs.motionOff || MediaQuery.disableAnimationsOf(context)) {
      return art;
    }
    return TweenAnimationBuilder<double>(
      key: ValueKey(variant),
      tween: Tween(begin: .94, end: 1),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) =>
          Transform.scale(scale: value, child: child),
      child: art,
    );
  }
}

class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.variant,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });

  final EmptyArtVariant variant;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// 紧凑模式：用于卡片内部（插画更小、间距更紧）。
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final artColor = context.actionColor;

    return Center(
      child: SingleChildScrollView(
        primary: false,
        padding: EdgeInsets.symmetric(
          horizontal: 24,
          vertical: compact ? 16 : 28,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EmptyArt(
              variant: variant,
              color: artColor,
              size: compact ? 76 : 112,
            ),
            SizedBox(height: compact ? 10 : 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTheme.fontBody,
                fontWeight: FontWeight.w600,
                color: context.textPrimary,
              ),
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  height: 1.5,
                  color: context.textSecondary,
                ),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  foregroundColor: context.textSecondary,
                  side: BorderSide(color: context.borderColor),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  minimumSize: const Size(0, 36),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm)),
                ),
                child: Text(actionLabel!,
                    style: const TextStyle(fontSize: AppTheme.fontSmall)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
