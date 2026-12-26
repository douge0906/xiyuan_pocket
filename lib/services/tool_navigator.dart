import 'package:flutter/material.dart';

import 'auth_gate.dart';
import 'tool_usage_storage.dart';
import '../pages/tools/grade_query_page.dart';
import '../pages/tools/exam_query_page.dart';
import '../pages/tools/empty_classroom_page.dart';
import '../pages/tools/my_study_page.dart';
import '../pages/tools/evaluation_hub_page.dart';
import '../pages/tools/resource_center_page.dart';
import '../pages/tools/xyl_calendar_page.dart';
import '../pages/tools/textbook_page.dart';
import '../pages/tools/campus_map_page.dart';
import '../pages/tools/handbook_page.dart';
import '../pages/tools/chaoxing_sync_page.dart';
import '../pages/tools/notebook_page.dart';
import '../pages/tools/cprint_page.dart';
import '../pages/tools/gomoku_page.dart';
import '../pages/tools/doudizhu_page.dart';
import '../pages/tools/cainiao_page.dart';
import '../pages/tools/principal_mailbox_page.dart';
import '../pages/tools/timetable_search_page.dart';
import '../pages/countdown_page.dart';
import 'app_locale.dart';

/// 全 App 共用的工具跳转逻辑（服务页复用）。
class ToolNavigator {
  /// **需要登录**（本机已存统一认证账号）才能使用的工具。
  ///
  /// 校历与地图不在此列 —— 前者是纯离线数据，后者是纯内置 3D 白模（离线单文件）。
  /// 教材要登录（走教务「选课 → 教材预订」，未登录拿不到数据）。
  /// 资源服务（原控制台）也要登录：未登录进去只有空列表和被拒的请求，
  /// 不如在入口就拦下，少一层「进去了又什么都不能点」的困惑。
  static const Set<String> loginRequired = {
    'grade_push',
    'exam_query',
    'empty_classroom',
    'textbook',
    'my_study',
    'library',
    // 学习通同步：要先把学校账号登进来（App 的登录闸门），
    // 进页面后它自己再要一份学习通账号。两道门是分开的。
    'chaoxing_sync',
    // 云打印扫描件：拿的是「你这个学号在图书馆云打印里的扫描记录」，
    // 没有登录就没有身份可查。
    'cprint_scan',
    // 在线课表：上传那份要挂设备归属，"我的上传"也靠它认人。
    'timetable_library',
  };

  static Future<void> open(
    BuildContext context,
    String toolId, {
    bool isCloud = false,
    // 2026-11-05（用户 m24495 #3）：倒数日组件点某一格时把槽位序号带进来。
    // 其余工具用不到，保持可选、默认 null，老调用点一行不用改。
    Object? arguments,
    VoidCallback? onViewed,
  }) async {
    // ① 需要登录的先过闸门：未登录 → 下方弹横条「请登录后才能使用」，**不跳转**
    if (loginRequired.contains(toolId)) {
      final ok = await AuthGate.ensureLoggedIn(context);
      if (!ok) return;
    }
    if (!context.mounted) return;

    // ② 记一次使用（只统计真正打开了的）
    ToolUsageStorage.increment(toolId, isCloud: isCloud);

    switch (toolId) {
      case 'grade_push':
        final route=Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GradeQueryPage()));
        if(onViewed!=null){await route;onViewed();}
        break;
      case 'exam_query':
        final route=Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ExamQueryPage()));
        if(onViewed!=null){await route;onViewed();}
        break;
      case 'empty_classroom':
        Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const EmptyClassroomPage()));
        break;
      case 'my_study':
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const MyStudyPage()));
        break;
      case 'student_evaluation':
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const EvaluationHubPage()));
        break;
      case 'xyl_calendar':
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const XylCalendarPage()));
        break;
      case 'library':
        Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const ResourceCenterPage()));
        break;
      // 地图不需要登录（纯内置 3D 白模，离线单文件）；教材已在上面过闸门
      case 'textbook':
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const TextbookPage()));
        break;
      case 'campus_map':
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const CampusMapPage()));
        break;
      // 锡院学生手册：纯内置数据，不需要登录、不联网、不拨号。
      case 'student_handbook':
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const HandbookPage()));
        break;
      // 2026-11-05：补倒数日分支。原来这里没有 case 'countdown'，
      // 桌面倒数日组件点击会落到 default 弹「该工具正在开发中」——
      // 用户从来没从组件真正进过倒数日页（用户 m24495 #3 报的
      // 「载入窗口小组件时出现问题」就是这个）。
      case 'notebook':
        await Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const NotebookPage()));
        break;
      // 五子棋：单人模式不需要登录；多人模式在页内自己过登录闸门。
      case 'gomoku':
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const GomokuPage()));
        break;
      case 'doudizhu':
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const DoudizhuPage()));
        break;
      case 'cainiao_pickup':
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const CainiaoPage()));
        break;
      case 'principal_mailbox':
        Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const PrincipalMailboxPage()));
        break;
      // 学习通同步：独立的服务项页面（绑定 / 同步 / 解绑都在页内）。
      case 'chaoxing_sync':
        final route=Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ChaoxingSyncPage()));
        if(onViewed!=null){await route;onViewed();}
        break;
      // 图书馆云打印：一个页面五个页签（上传 / 打印文档 / 扫描文档 /
      // 打印点 / 使用记录），与网页版的功能划分一致。
      case 'cprint_scan':
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const CprintPage()));
        break;
      // 锡院在线课表：主入口在课表页的导入面板，这里是服务页的次入口。
      case 'timetable_library':
        Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const TimetableSearchPage()));
        break;
      case 'countdown':
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => CountdownPage(
            initialSlot: arguments is int ? arguments : -1,
          ),
        ));
        break;
      default:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.tr('该工具正在开发中'))),
        );
    }
  }
}
