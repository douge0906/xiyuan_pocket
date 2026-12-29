import 'package:flutter/material.dart';

import '../../models/course_day_summary.dart';
import '../../services/app_locale.dart';
import '../../services/course_storage.dart';
import '../../theme/app_theme.dart';
import '../../widgets/deer_art.dart';

/// 点击摘要和点击下方课程计数，进入同一天所在的教学周。
class CourseSummaryTile extends StatelessWidget {
  const CourseSummaryTile(
      {super.key, required this.summary, required this.onTap});

  final CourseDaySummary summary;
  final VoidCallback onTap;

  static String _time(DateTime d) =>
      "${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}";

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final course = summary.course;
    final status = summary.status;
    final subtitle = switch (status) {
      CourseDayStatus.empty => '还没有课表',
      CourseDayStatus.free => '这一天没有课',
      CourseDayStatus.complete => '今天的课已结束',
      CourseDayStatus.inClass => '正在上课',
      CourseDayStatus.next => '下一节课',
      CourseDayStatus.first => '当天第一节课',
      CourseDayStatus.conflict => '上课时间重叠',
      CourseDayStatus.unknownTime => '上课时间待确认',
    };
    final title = course == null
        ? S.tr(switch (status) {
            CourseDayStatus.empty => '打开课表',
            CourseDayStatus.conflict => '查看冲突课程',
            _ => '查看课表',
          })
        : CourseStorage.showNameOnCardCache
            ? course.name
            : S.trArgs('第{label}节', {
                'label': course.startSlot == course.endSlot
                    ? course.startSlot
                    : '${course.startSlot}–${course.endSlot}'
              });
    final room = CourseStorage.showClassroomOnCardCache
        ? course?.classroom.trim() ?? ''
        : '';
    final tone = status == CourseDayStatus.conflict
        ? t.warning
        : status == CourseDayStatus.inClass
            ? t.success
            : t.actionInk;
    return Ink(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [t.heroFill, t.heroGlow],
        ),
      ),
      child: InkWell(
        key: const ValueKey('home-course-summary'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: LayoutBuilder(builder: (ctx, box) {
            final width =
                MediaQuery.textScalerOf(ctx).scale(14) > 17 ? 76.0 : 106.0;
            return Row(children: [
              Expanded(
                  child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 9,
                      runSpacing: 3,
                      children: [
                        Text(S.tr(subtitle),
                            style: TextStyle(
                                fontSize: AppTheme.fontSmall,
                                fontWeight: FontWeight.w700,
                                color: tone)),
                        if (course != null)
                          Text(
                              '${_time(summary.start!)}–${_time(summary.end!)}',
                              style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: AppTheme.fontSmall,
                                  color: t.inkSecondary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ])),
                      ]),
                  const SizedBox(height: 6),
                  Text(title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppTheme.fontHeading,
                        fontWeight: FontWeight.w800,
                        color: t.heroInk,
                        height: 1.25,
                      )),
                  if (room.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Row(children: [
                      Icon(Icons.place_outlined, size: 16, color: t.actionInk),
                      const SizedBox(width: 3),
                      Expanded(
                          child: Text(room,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: AppTheme.fontBody,
                                  height: 1.25,
                                  fontWeight: FontWeight.w600,
                                  color: t.heroInk))),
                    ]),
                  ],
                ],
              )),
              if (box.maxWidth >= 235) ...[
                const SizedBox(width: 6),
                CampusDeer(CampusScene.home,
                    width: width.clamp(64.0, box.maxWidth * .34)),
              ],
            ]);
          }),
        ),
      ),
    );
  }
}
