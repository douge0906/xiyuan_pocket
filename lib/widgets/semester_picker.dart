import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../models/academic_term.dart';
import '../services/app_locale.dart';
import '../theme/app_theme.dart';

/// 统一的学期选择器。
///
/// 2026-11-04（用户 m19892 #1）：原来的实现是一列长列表（`ListView` 逐行
/// `InkWell`），一学期一行、8 个学期塞满一屏还得滚 —— 用户要求改成
/// **和待办里一致的滚轮选择器**，并且标签缩短成 `26-27-1` 这种写法。
///
/// 样式沿用 `add_todo_dialog.dart` 里那套：`CupertinoPicker` +
/// `itemExtent 40` + `useMagnifier 1.04` + 上下 `ShaderMask` 渐隐，
/// 不画分隔线（外框已有 1px 边框）。**纯白底**，不跟随深色模式 ——
/// 用户明确要求过「选择类弹窗统一用白色」。
///
/// 返回：选中的下标；直接关闭返回 null。
Future<int?> showSemesterPicker(
  BuildContext context, {
  required List<String> labels,
  required int currentIndex,
  String title = '选择学期',
}) {
  if (labels.isEmpty) return Future<int?>.value();
  final safeIndex = currentIndex.clamp(0, labels.length - 1);

  return showDialog<int>(
    context: context,
    builder: (ctx) {
      const ink = Color(0xFF1F1F1F);
      const sub = Color(0xFF9CA3AF);
      const border = Color(0xFFE8E8EE);

      return _SemesterWheelDialog(
        labels: labels,
        initialIndex: safeIndex,
        title: title,
        ink: ink,
        sub: sub,
        border: border,
      );
    },
  );
}

class _SemesterWheelDialog extends StatefulWidget {
  const _SemesterWheelDialog({
    required this.labels,
    required this.initialIndex,
    required this.title,
    required this.ink,
    required this.sub,
    required this.border,
  });

  final List<String> labels;
  final int initialIndex;
  final String title;
  final Color ink;
  final Color sub;
  final Color border;

  @override
  State<_SemesterWheelDialog> createState() => _SemesterWheelDialogState();
}

class _SemesterWheelDialogState extends State<_SemesterWheelDialog> {
  late int _index = widget.initialIndex;
  late final FixedExtentScrollController _ctrl =
      FixedExtentScrollController(initialItem: widget.initialIndex);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final compact =
        mq.size.height - mq.viewInsets.vertical - mq.padding.vertical < 422;
    final accent = AppTheme.primaryColor;
    Widget caption(String label, {Color? color}) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(S.tr(label),
            maxLines: 1,
            style: TextStyle(
                fontSize: AppTheme.fontBody,
                color: color,
                fontWeight: FontWeight.w600)));
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(
          horizontal: compact ? 16 : 24, vertical: compact ? 10 : 40),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        side: BorderSide(color: widget.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: LayoutBuilder(builder: (ctx, box) {
          // 优先保留可操作的滚轮和确认行。分屏或键盘正在收起时，标题退让。
          final header = box.maxHeight >= 186;
          return Semantics(
              namesRoute: true,
              label: header ? null : S.tr(widget.title),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (header) ...[
                  Padding(
                    padding: EdgeInsets.fromLTRB(18, compact ? 4 : 12, 8, 4),
                    child: Row(children: [
                      Expanded(
                          child: Align(
                              alignment: Alignment.centerLeft,
                              child: caption(widget.title, color: widget.ink))),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(Icons.close_rounded,
                            size: 20, color: widget.sub),
                        tooltip: S.tr('关闭'),
                        visualDensity: VisualDensity.compact,
                      ),
                    ]),
                  ),
                  Divider(height: 1, color: widget.border),
                ],
                Flexible(child: _wheel()),
                Padding(
                    padding: EdgeInsets.fromLTRB(
                        14, compact ? 4 : 8, 14, compact ? 6 : 12),
                    child: Row(children: [
                      Expanded(
                          child: TextButton(
                              onPressed: () => Navigator.of(context).pop(),
                              child:
                                  caption('取消', color: Colors.grey.shade700))),
                      const SizedBox(width: 8),
                      Expanded(
                          child: FilledButton(
                              onPressed: () =>
                                  Navigator.of(context).pop(_index),
                              style: FilledButton.styleFrom(
                                  backgroundColor: accent,
                                  foregroundColor:
                                      AppTheme.foregroundOn(accent),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12),
                                  minimumSize: const Size(0, 44),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                          AppTheme.radiusMd))),
                              child: caption('确定'))),
                    ])),
              ]));
        }),
      ),
    );
  }

  Widget _wheel() {
    return SizedBox(
        height: 200,
        child: ShaderMask(
            shaderCallback: (rect) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.white,
                      Colors.white,
                      Colors.transparent
                    ],
                    stops: [
                      0.0,
                      0.18,
                      0.82,
                      1.0
                    ]).createShader(rect),
            blendMode: BlendMode.dstIn,
            child: CupertinoPicker(
                scrollController: _ctrl,
                itemExtent: 40,
                useMagnifier: true,
                magnification: 1.04,
                selectionOverlay: const SizedBox.shrink(),
                onSelectedItemChanged: (i) => _index = i,
                children: [
                  for (final label in widget.labels)
                    Center(
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(label,
                                style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w500,
                                    color: widget.ink)))),
                ])));
  }
}

/// 生成最近 [terms] 个学期的短标签（默认 8 个 = 4 学年）。
///
/// 2026-11-04（用户 m19892 #1）：格式从 `2025-2026 第1学期` 改成
/// **`25-26-1`** —— 用户原话给的样例就是这种写法，一排能看全四年，
/// 滚轮里也不再被折行。
///
/// 口径复用 [recentAcademicTerms]（1 月寒假属上一年第一学期），
/// 不许再写第二套 `month >= 8` 二分：那样 1 月会被算成第二学期。
List<String> recentSemesterLabels({int terms = 8}) {
  return recentAcademicTerms(terms).map(shortTermLabel).toList();
}

/// 单个学期的短标签：`25-26-1`。
///
/// `AcademicTerm.term` 的取值是 3（第一学期）/ 12（第二学期），
/// 统一折成 1 / 2，与用户给的样例一致。
String shortTermLabel(AcademicTerm t) {
  final a = (t.year % 100).toString().padLeft(2, '0');
  final b = ((t.year + 1) % 100).toString().padLeft(2, '0');
  final half = t.term == 3 ? 1 : 2;
  return '$a-$b-$half';
}
