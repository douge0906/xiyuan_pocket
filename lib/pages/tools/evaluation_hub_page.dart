import '../../widgets/style_chrome.dart';
import 'package:flutter/material.dart';
import '../../services/auth_gate.dart';
import '../../services/student_evaluation.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_card.dart';
import 'course_evaluation_page.dart';
import 'student_evaluation_page.dart';

class EvaluationHubPage extends StatelessWidget {
  const EvaluationHubPage({super.key});
  @override
  Widget build(BuildContext context) {
    Widget link(IconData icon, String title, String note, Widget destination,
            {bool school = false}) =>
        AppCard(
            radius: AppTheme.radiusLg,
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                leading:
                    Icon(icon, color: Theme.of(context).colorScheme.primary),
                title: Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle:
                    Text(note, style: TextStyle(color: context.textSecondary)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  if (school && !await AuthGate.ensureLoggedIn(context)) return;
                  if (!context.mounted) return;
                  await Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => destination));
                }));
    Widget heading(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 0, 12),
        child: Text(text,
            style: TextStyle(
                color: context.textSecondary, fontWeight: FontWeight.w600)));
    return StyledPageScaffold(
        appBar: AppBar(
            backgroundColor: context.styledBarColor,
            scrolledUnderElevation: 0,
            centerTitle: true,
            title: const Text('一键教评')),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(16), children: [
          heading('教学质量保障系统 · 统一认证'),
          link(Icons.school_outlined, '课程评价', '拖动排名、逐题填写和重新教评',
              const CourseEvaluationPage(),
              school: true),
          heading('奥蓝 · 使用独立账号'),
          link(
              Icons.co_present_outlined,
              '班主任评价',
              '按目标总分分配各项得分',
              const StudentEvaluationPage(
                  initialRole: StudentEvaluationKind.adviser)),
          link(
              Icons.support_agent_outlined,
              '辅导员评价',
              '查看指标并核对测评结果',
              const StudentEvaluationPage(
                  initialRole: StudentEvaluationKind.counselor)),
          link(Icons.groups_outlined, '同学互评', '按各项上限一键填满，核对后保存',
              const StudentEvaluationPage(peers: true)),
        ])));
  }
}
