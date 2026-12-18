import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../theme/app_theme.dart';

/// 掌上锡院录入型弹窗的统一样式。字段提示通过 [field] 提供。
class EntryDialog extends StatelessWidget {
  const EntryDialog({
    super.key,
    required this.title,
    required this.action,
    required this.onSave,
    required this.children,
    this.error,
    this.busy = false,
    this.pinActionAboveKeyboard = false,
  });

  final String title;
  final String action;
  final VoidCallback onSave;
  final List<Widget> children;
  final String? error;
  final bool busy;
  final bool pinActionAboveKeyboard;

  static InputDecoration field(BuildContext context, String hint,
      {IconData? icon}) {
    final outline = OutlineInputBorder(
      borderRadius: AppTheme.radiusMdAll,
      borderSide: BorderSide.none,
    );
    return InputDecoration(
      hintText: hint,
      hintStyle:
          TextStyle(color: context.textSecondary, fontSize: AppTheme.fontBody),
      prefixIcon: icon == null
          ? null
          : Icon(icon, size: 18, color: context.textSecondary),
      filled: true,
      fillColor: context.textPrimary.withValues(alpha: .05),
      border: outline,
      enabledBorder: outline,
      focusedBorder: outline.copyWith(
          borderSide: BorderSide(color: context.textSecondary)),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    );
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final available = MediaQuery.sizeOf(context).height - keyboard;
    final compact = available < (pinActionAboveKeyboard ? 220 : 340);
    final save = FilledButton(
      onPressed: busy ? null : onSave,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 46),
        shape: RoundedRectangleBorder(borderRadius: AppTheme.radiusMdAll),
      ),
      child: busy
          ? const SizedBox.square(
              dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : Text(action),
    );
    return Dialog(
      backgroundColor: context.cardColor,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        side: BorderSide(color: context.borderColor),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 410),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 4),
              child: Row(children: [
                Expanded(
                    child: Text(title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: AppTheme.fontHeading,
                            fontWeight: FontWeight.w600,
                            color: context.textPrimary))),
                if (pinActionAboveKeyboard && keyboard > 0 && !compact)
                  IconButton(
                    tooltip: S.tr('收起键盘'),
                    onPressed: () =>
                        FocusManager.instance.primaryFocus?.unfocus(),
                    icon: const Icon(Icons.keyboard_hide_outlined, size: 20),
                  ),
                IconButton(
                  tooltip: S.tr('关闭'),
                  onPressed: busy ? null : () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ]),
            ),
            Flexible(
              child: SingleChildScrollView(
                keyboardDismissBehavior: pinActionAboveKeyboard
                    ? ScrollViewKeyboardDismissBehavior.onDrag
                    : ScrollViewKeyboardDismissBehavior.manual,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ...children,
                    if (compact) ...[
                      if (error != null)
                        Text(error!,
                            style: TextStyle(color: context.dangerColor)),
                      const SizedBox(height: 12),
                      save,
                    ],
                  ],
                ),
              ),
            ),
            if (!compact) ...[
              if (error != null)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                  child: Text(error!,
                      style: TextStyle(color: context.dangerColor)),
                ),
              Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20,
                      pinActionAboveKeyboard && keyboard > 0 ? 10 : 20),
                  child: save),
            ],
          ],
        ),
      ),
    );
  }
}
