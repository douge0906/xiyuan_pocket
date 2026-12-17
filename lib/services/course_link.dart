import 'dart:convert';
import '../models/course_model.dart';

/// 一门课有多个上课安排，按课表、课程和教师分组。旧笔记按原名称继续可见。
class CourseLink {
  const CourseLink(this.name, this.key);
  final String name, key;
  factory CourseLink.forLesson(String table, Course lesson) => CourseLink(
      lesson.name,
      jsonEncode([table, lesson.name.trim(), lesson.teacher.trim()]));
  bool matches(String title, String reference) =>
      reference.isEmpty || key.isEmpty
          ? title.trim() == name.trim()
          : reference == key;
}
