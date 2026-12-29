import 'package:flutter/widgets.dart';

import '../services/course_storage.dart';

/// 将草稿限定在这一棵课表组件树下，避免两个预览相互覆盖。
class CourseDisplayScope extends InheritedWidget {
  const CourseDisplayScope({
    super.key,
    required this.display,
    required super.child,
  });

  final CourseDisplay display;

  static CourseDisplay of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<CourseDisplayScope>()
          ?.display ??
      CourseStorage.display;

  @override
  bool updateShouldNotify(CourseDisplayScope oldWidget) =>
      oldWidget.display != display;
}
