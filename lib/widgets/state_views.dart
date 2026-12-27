import 'package:flutter/material.dart';

import 'empty_state_art.dart';
import '../theme/app_theme.dart';

/// 列表空状态与错误状态共享锡小鹿插画。
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.message,
    this.hint,
    this.icon = Icons.inbox_outlined,
    this.action,
    this.padding = const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
    this.artVariant = EmptyArtVariant.box,
  });

  final String message;
  final String? hint;
  final IconData icon;

  /// 手绘插画变体（默认「空纸箱」）。
  final EmptyArtVariant artVariant;

  final Widget? action;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final artColor = context.actionColor;
    return Center(
      child: SingleChildScrollView(
        primary: false,
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EmptyArt(variant: artVariant, color: artColor, size: 100),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTheme.fontBody,
                fontWeight: FontWeight.w600,
                color: context.textPrimary,
              ),
            ),
            if (hint != null) ...[
              const SizedBox(height: 6),
              Text(
                hint!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  height: 1.6,
                  color: context.textSecondary,
                ),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 16),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// 列表 / 内容页的通用加载骨架。
///
/// 代替裸转圈：用户能看到「马上会出现几行内容」，数据到达时布局也不会跳。
/// 只做一条呼吸动画；系统开启「减少动态效果」时保持静态。
class LoadingState extends StatefulWidget {
  const LoadingState({
    super.key,
    this.rows = 4,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
  });

  final int rows;
  final EdgeInsets padding;

  @override
  State<LoadingState> createState() => _LoadingStateState();
}

class _LoadingStateState extends State<LoadingState>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.onSurface;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    const widths = [1.0, 0.82, 0.92, 0.66];
    return Padding(
      padding: widget.padding,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = still ? 0.45 : 0.25 + _c.value * 0.35;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < widget.rows; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: widths[i % widths.length],
                    child: Container(
                      height: 14,
                      decoration: BoxDecoration(
                        color: base.withValues(alpha: t * 0.18),
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// 错误 + 重试。与 [EmptyState] 同一套字号与间距，只有图标与按钮不同。
class ErrorState extends StatelessWidget {
  const ErrorState({
    super.key,
    required this.message,
    required this.onRetry,
    this.retryLabel = '重试',
    this.icon = Icons.cloud_off_rounded,
    this.padding = const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
  });

  final String message;
  final VoidCallback onRetry;
  final String retryLabel;
  final IconData icon;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final artColor = context.actionColor;
    return Center(
      child: SingleChildScrollView(
        primary: false,
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EmptyArt(
                variant: EmptyArtVariant.offline, color: artColor, size: 100),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTheme.fontBody,
                height: 1.6,
                color: context.textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: Text(retryLabel),
            ),
          ],
        ),
      ),
    );
  }
}
