import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../theme/app_theme.dart';

/// 只在当前列表中查找。由页面持有输入和筛选条件，切换数据源时一起重置。
class LocalResultSearch extends StatelessWidget {
  const LocalResultSearch({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(t.radiusMd),
      borderSide: BorderSide(color: t.hairline),
    );
    return TextField(
      controller: controller,
      textInputAction: TextInputAction.search,
      autocorrect: false,
      enableSuggestions: false,
      onChanged: (_) => onChanged(),
      onSubmitted: (_) => FocusScope.of(context).unfocus(),
      style: TextStyle(fontSize: AppTheme.fontBody, color: t.ink),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle:
            TextStyle(fontSize: AppTheme.fontSmall, color: t.inkSecondary),
        filled: true,
        fillColor: t.surface,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        prefixIcon: Icon(Icons.search_rounded, color: t.inkSecondary, size: 21),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: S.tr('清除搜索'),
                onPressed: () {
                  controller.clear();
                  onChanged();
                },
                icon: const Icon(Icons.close_rounded, size: 19),
              ),
        enabledBorder: border,
        focusedBorder: border.copyWith(
            borderSide: BorderSide(color: t.accent, width: 1.5)),
      ),
    );
  }
}
