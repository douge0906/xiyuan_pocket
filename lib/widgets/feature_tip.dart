import '../services/app_locale.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/storage_service.dart';
import 'coach_tip.dart';
import '../theme/app_theme.dart';
import 'app_card.dart';
import 'style_chrome.dart';

/// 引导和「使用技巧」采用同一份文案。关闭后不会影响下面的操作。
enum FeatureHelp {
  home(Icons.dashboard_customize_outlined, '定制你的首页',
      '点这里进入首页个性化，可以选择要显示的卡片，调整首页布局。'),
  classroom(Icons.meeting_room_outlined, '找一间空教室',
      '点「快速查询」查今天空闲的教室。结果中点星标收藏楼栋，点地图查看位置。'),
  calendar(Icons.calendar_month_outlined, '校历也能看日程',
      '切换到月视图，打开个人日程。点日期可查看当天安排、跳到对应周或添加待办。'),
  resources(
      Icons.folder_open_rounded,
      '下载的资料在哪里',
      kIsWeb
          ? '下载交给浏览器处理。iPhone 可在浏览器的下载列表或「文件」中的下载目录查看。'
          : '新文件可在手机「下载」中查找。旧文件可从右上角「我的下载」另存到手机。'),
  gomoku(Icons.grid_4x4, '五子棋 · 音乐与复盘', '点右上角的调节图标可试听音效、打开配乐。点「棋局复盘」可逐手回看。'),
  cards(Icons.style_outlined, '斗地主 · 音乐与出牌', '点右上角的调节图标设置音效和配乐。对局中点历史图标回看出牌。'),
  backup(Icons.folder_zip_outlined, '换手机前先备份',
      '笔记和手动待办分别导出，导入前可预览新增数量。备份是明文文件，请妥善保管。'),
  tasks(
      Icons.swipe_outlined, '批量处理待办', '这里只显示手动添加的单次待办。右滑完成，左滑查看更多操作，勾选多项可一起处理。'),
  course(Icons.touch_app_outlined, '课表 · 调课与停课',
      '长按课程选择本次调课或停课。点停课虚影可恢复。要换调课方式，打开课表设置的「布局」。'),
  notes(Icons.note_alt_outlined, '记事本 · 草稿与回收站',
      '点右上方的文件夹查看草稿和回收站。编辑时可用笔记工具找回历史文本。'),
  exams(Icons.edit_calendar_outlined, '考试 · 修改信息',
      '点当学期考试卡片的铅笔修改安排。同步考试只在本机修改，可以恢复同步值。'),
  inbox(Icons.mark_email_unread_outlined, '消息 · 收藏与置顶',
      '长按消息可收藏或置顶。打开筛选菜单可只看未读、收藏或关注的消息。'),
  brief(Icons.snooze_outlined, '锡小鹿 · 稍后提醒', '展开每日消息，点提醒旁的更多操作，可让它一小时后或明早再出现。');

  const FeatureHelp(this.icon, this.title, this.text);
  final IconData icon;
  final String title, text;
}

const _disable = 'inline_tips_disabled_v1';

/// 绑定到按钮本身，实际位置随安全区、字号及各套样式变化。
class FeatureTip extends StatefulWidget {
  const FeatureTip(this.help,
      {super.key, required this.child, this.enabled = true});
  final FeatureHelp help;
  final Widget child;
  final bool enabled;
  @override
  State<FeatureTip> createState() => _FeatureTipState();
}

class _FeatureTipState extends State<FeatureTip> {
  bool visible = false, checked = false;
  String get _id => 'feature_${widget.help.name}';

  void _check() {
    if (!widget.enabled ||
        checked ||
        !TickerMode.of(context) ||
        !(ModalRoute.isCurrentOf(context) ?? true)) {
      return;
    }
    checked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_disable) == true ||
          await StorageService.loadGuideSeen(_id)) {
        return;
      }
      if (!mounted) return;
      if (!widget.enabled ||
          !TickerMode.of(context) ||
          !(ModalRoute.isCurrentOf(context) ?? true)) {
        checked = false;
        return;
      }
      setState(() => visible = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    _check();
    final active =
        TickerMode.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    return Stack(fit: StackFit.passthrough, children: [
      widget.child,
      if (visible && active && widget.enabled)
        Positioned.fill(
            child: CoachTipOverlay(
          title: S.tr(widget.help.title),
          message: S.tr(widget.help.text),
          anchorContext: context,
          onDismissed: () {
            setState(() => visible = false);
            StorageService.saveGuideSeen(_id);
          },
        )),
    ]);
  }
}

class _HelpCard extends StatelessWidget {
  const _HelpCard(this.help);
  final FeatureHelp help;
  @override
  Widget build(BuildContext context) => AppCard(
      radius: AppTheme.radiusMd,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
                color: context.actionColor.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(10)),
            child: Icon(help.icon, color: context.actionColor, size: 19)),
        const SizedBox(width: 10),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(S.tr(help.title),
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: context.textPrimary)),
          const SizedBox(height: 4),
          Text(S.tr(help.text),
              style: TextStyle(
                  fontSize: 13, height: 1.45, color: context.textSecondary)),
        ])),
      ]));
}

class UsageTipsPage extends StatefulWidget {
  const UsageTipsPage({super.key});
  @override
  State<UsageTipsPage> createState() => _UsageTipsPageState();
}

class _UsageTipsPageState extends State<UsageTipsPage> {
  bool? enabled, longPress;
  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final p = await SharedPreferences.getInstance();
    final hidden =
        await StorageService.loadGuideSeen('course_long_press_closed');
    if (mounted) {
      setState(() {
        enabled = p.getBool(_disable) != true;
        longPress = !hidden;
      });
    }
  }

  @override
  Widget build(BuildContext context) => StyledPageScaffold(
      appBar: AppBar(title: const Text('使用技巧')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('首次使用提示卡'),
            value: enabled == true,
            onChanged: enabled == null
                ? null
                : (v) async {
                    final p = await SharedPreferences.getInstance();
                    await p.setBool(_disable, !v);
                    if (mounted) setState(() => enabled = v);
                  }),
        SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('课表长按提示'),
            value: longPress == true,
            onChanged: longPress == null
                ? null
                : (v) async {
                    await StorageService.setGuideSeen(
                        'course_long_press_closed', !v);
                    if (mounted) setState(() => longPress = v);
                  }),
        const SizedBox(height: 12),
        for (final help in FeatureHelp.values) _HelpCard(help),
      ])));
}
