import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 大厅和等待页共享同一组操作，在大字体和窄屏下改为纵向排列。
class GomokuActions extends StatelessWidget {
  const GomokuActions({super.key, required this.first, this.second});

  final Widget first;
  final Widget? second;

  static final style = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(0, 46)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: AppTheme.radiusMdAll),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final other = second;
      if (other == null) return SizedBox(width: double.infinity, child: first);
      if (constraints.maxWidth < 320 ||
          MediaQuery.textScalerOf(context).scale(14) > 17) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, const SizedBox(height: 8), other],
        );
      }
      return Row(children: [
        Expanded(child: first),
        const SizedBox(width: 10),
        Expanded(child: other),
      ]);
    });
  }
}
