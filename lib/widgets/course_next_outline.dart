import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 当天已经排好版的有效课次。只绘制提示，不拦截课程卡的点击和长按。
class CourseNextOutline extends StatefulWidget {
  const CourseNextOutline({
    super.key,
    required this.cells,
    required this.radius,
    this.now = DateTime.now,
  });

  // 冲突或考试也占用时间，但不在它们上面叠加描边。
  final Map<DateTime, Rect?> cells;
  final double radius;
  final DateTime Function() now;

  static DateTime? upcoming(Iterable<DateTime> times, DateTime now) {
    DateTime? next;
    for (final start in times) {
      if (DateUtils.isSameDay(start, now) &&
          start.isAfter(now) &&
          (next == null || start.isBefore(next))) {
        next = start;
      }
    }
    return next;
  }

  @override
  State<CourseNextOutline> createState() => _CourseNextOutlineState();
}

class _CourseNextOutlineState extends State<CourseNextOutline> {
  Timer? _bell;
  DateTime? _next;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => setState(_schedule));
    _schedule();
  }

  @override
  void didUpdateWidget(CourseNextOutline oldWidget) {
    super.didUpdateWidget(oldWidget);
    _schedule();
  }

  // 只在下节课开始时移动一次，不轮询，也不重建整张课表。
  void _schedule() {
    _bell?.cancel();
    final now = widget.now();
    final next = _next = CourseNextOutline.upcoming(widget.cells.keys, now);
    if (next != null) {
      _bell = Timer(next.difference(now), () => setState(_schedule));
    }
  }

  @override
  void dispose() {
    _bell?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cell = widget.cells[_next];
    if (cell == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: Stack(children: [
        Positioned.fromRect(
          rect: cell,
          child: DecoratedBox(
            key: const ValueKey('next-course-outline'),
            decoration: BoxDecoration(
              border: Border.all(width: 1.6, color: context.tokens.actionInk),
              borderRadius: BorderRadius.circular(widget.radius),
            ),
          ),
        ),
      ]),
    );
  }
}
