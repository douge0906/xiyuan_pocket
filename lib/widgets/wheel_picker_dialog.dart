import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../services/app_locale.dart';
import '../theme/app_theme.dart';

/// 同一套白底滚轮用于学期、考试时刻与手动待办提醒。
class WheelPickerDialog extends StatelessWidget {
  const WheelPickerDialog(
      {super.key,
      required this.title,
      required this.onConfirm,
      required this.child});
  final String title;
  final VoidCallback onConfirm;
  final Widget child;
  static const ink = Color(0xFF1F1F1F);
  static const border = Color(0xFFE8E8EE);
  static const sub = Color(0xFF636A75);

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
        side: BorderSide(color: border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: LayoutBuilder(builder: (ctx, box) {
          // 优先保留可操作的滚轮和确认行。分屏或键盘正在收起时，标题退让。
          final header = box.maxHeight >= 186;
          final close = IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close_rounded, size: 20, color: sub),
              tooltip: S.tr('关闭'),
              visualDensity: VisualDensity.compact);
          return Semantics(
              namesRoute: true,
              label: header ? null : S.tr(title),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (header) ...[
                  Padding(
                    padding: EdgeInsets.fromLTRB(18, compact ? 4 : 12, 8, 4),
                    child: Row(children: [
                      Expanded(
                          child: Align(
                              alignment: Alignment.centerLeft,
                              child: caption(title, color: ink))),
                      close,
                    ]),
                  ),
                  Divider(height: 1, color: border),
                ],
                Flexible(
                    child: header
                        ? child
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                                const SizedBox(width: 40),
                                Expanded(child: child),
                                close
                              ])),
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
                              onPressed: onConfirm,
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
}

class PickerWheel extends StatelessWidget {
  const PickerWheel(
      {super.key,
      required this.labels,
      required this.controller,
      required this.onSelected});
  final List<String> labels;
  final FixedExtentScrollController controller;
  final ValueChanged<int> onSelected;
  @override
  Widget build(BuildContext context) {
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
                scrollController: controller,
                itemExtent: (MediaQuery.textScalerOf(context).scale(17) * 1.5)
                    .clamp(40.0, 66.0),
                useMagnifier: true,
                magnification: 1.04,
                selectionOverlay: const SizedBox.shrink(),
                onSelectedItemChanged: onSelected,
                children: [
                  for (final label in labels)
                    Center(
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(label,
                                style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w500,
                                    color: WheelPickerDialog.ink)))),
                ])));
  }
}
