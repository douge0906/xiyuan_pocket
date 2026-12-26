import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/service_group.dart';
import '../models/tool_model.dart';
import '../services/app_locale.dart';
import '../services/haptics.dart';
import '../theme/app_theme.dart';
import 'service_icon.dart';

/// 每次介绍一项服务，向左启用，向右暂时隐藏。
/// 卡片和按钮共用相同的决定回调。
class ServiceIntroOverlay extends StatefulWidget {
  const ServiceIntroOverlay({
    super.key,
    required this.tools,
    required this.onDecided,
    required this.onAcceptAll,
    required this.onFinished,
  });

  /// 还没被处理过的服务，第一张在最上面。
  final List<ToolModel> tools;

  /// 用户对某一条做了决定：`enabled` 为 true 表示启用（保留），false 表示不启用。
  final void Function(ToolModel tool, bool enabled) onDecided;

  /// 一键把剩下的服务全部启用（不再逐张确认）。
  final VoidCallback onAcceptAll;

  /// 全部处理完（或被划完）。
  final VoidCallback onFinished;

  @override
  State<ServiceIntroOverlay> createState() => _ServiceIntroOverlayState();
}

class _ServiceIntroOverlayState extends State<ServiceIntroOverlay>
    with TickerProviderStateMixin {
  // 三套动画各自独立：进场、飞出、点击别处抖动。
  // ⚠️ 必须是 TickerProviderStateMixin（多 ticker），Single 那个会直接抛。
  late final AnimationController _enter;
  late final AnimationController _fly;
  late final AnimationController _shake;

  Offset _drag = Offset.zero;
  ToolModel? _flying;
  int _flyDir = -1; // -1 向左（启用） / 1 向右（不启用）

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    )..forward();
    _fly = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
    _shake = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _fly.addStatusListener((s) {
      if (s != AnimationStatus.completed) return;
      final tool = _flying;
      _flying = null;
      _drag = Offset.zero;
      _fly.reset();
      if (tool == null) return;
      widget.onDecided(tool, _flyDir < 0);
      if (!mounted) return;
      _enter.forward(from: 0);
    });
  }

  @override
  void didUpdateWidget(covariant ServiceIntroOverlay old) {
    super.didUpdateWidget(old);
    // 父级把某张牌去掉之后，牌堆要重新弹一下，否则看起来像卡住了。
    if (widget.tools.length != old.tools.length && widget.tools.isNotEmpty) {
      _enter.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    _fly.dispose();
    _shake.dispose();
    super.dispose();
  }

  void _decide(bool enabled) {
    if (_flying != null || widget.tools.isEmpty) return;
    setState(() {
      _flying = widget.tools.first;
      _flyDir = enabled ? -1 : 1;
    });
    _fly.forward(from: 0);
  }

  void _shakeIt() {
    if (_flying != null) return;
    Haptics.tap();
    _shake.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    if (widget.tools.isEmpty) {
      // 全部处理完，交给父级收尾（下一帧再动 setState，避免 build 期间改状态）。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onFinished();
      });
      return const SizedBox.shrink();
    }

    final total = widget.tools.length;
    // 2026-12-08 用户要求：确认一个才出现一个，不要一次把后面几张也摆出来。
    // 张数仍由父级列表决定；这里始终只渲染最上面一张，剩下的用圆点提示。
    const shown = 1;

    return Stack(
      children: [
          // 灰层：点它就抖一下卡片，不关闭 —— 用户要么做决定，要么点「知道了」。
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _shakeIt,
              child: AnimatedBuilder(
                animation: _enter,
                builder: (_, __) => ColoredBox(
                  color: Colors.black.withValues(alpha: 0.34 * _enter.value),
                ),
              ),
            ),
          ),
          Center(
            child: AnimatedBuilder(
              animation: Listenable.merge([_enter, _fly, _shake]),
              builder: (context, _) {
                final t = Curves.easeOutCubic.transform(_enter.value);
                return Transform.scale(
                  scale: 0.92 + 0.08 * t,
                  child: Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    // 🔴 2026-11-28：整组按可用高度缩。
                    // 之前牌堆 + 圆点 + 两个按钮 + 提示是固定高度，
                    // 在矮一些的屏幕上最下面那条会被挤出屏幕 ——
                    // 同学反馈「滑完没看到两张选择卡片」就是这个。
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: _body(context, isDark, shown, total),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _body(BuildContext context, bool isDark, int shown, int total) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 300,
          // 只渲染一张牌；高度留够拖动旋转的余量（转动后上下各多约 16px）。
          height: 340,
          child: Stack(
            alignment: Alignment.center,
            children: [
              for (var i = shown; i >= 1; i--) _slot(i - 1, isDark),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _dots(total),
        const SizedBox(height: 18),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _choiceCard(
              label: S.tr('不启用'),
              hint: S.tr('先放着'),
              icon: Icons.visibility_off_rounded,
              onTap: () => _decide(false),
              isDark: isDark,
            ),
            const SizedBox(width: 12),
            _choiceCard(
              label: S.tr('启用'),
              hint: S.tr('加到服务页'),
              icon: Icons.check_rounded,
              onTap: () => _decide(true),
              isDark: isDark,
              strong: true,
            ),
          ],
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _flying == null ? widget.onAcceptAll : null,
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: BorderSide(color: Colors.white.withValues(alpha: 0.30)),
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            textStyle: const TextStyle(fontSize: AppTheme.fontSmall),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            ),
          ),
          icon: const Icon(Icons.done_all_rounded, size: 17),
          label: Text(S.trArgs('一键加入全部（{n}）', {'n': total})),
        ),
        const SizedBox(height: 10),
        Text(
          S.tr('也可以直接把卡片往左 / 往右滑'),
          style: TextStyle(
            fontSize: AppTheme.fontCaption,
            color: Colors.white.withValues(alpha: 0.62),
          ),
        ),
      ],
    );
  }

  /// 一张牌的位置。`i == 0` 是最上面那张（可拖动）。
  Widget _slot(int i, bool isDark) {
    final top = i == 0;
    final scale = 1 - i * 0.05;
    // 🔴 2026-11-27：offsetY 原来是正的（往下），而 scale < 1 又把牌缩到中间，
    //    两个效果叠起来正好让后面的牌被最上面那张整块盖住 —— 看起来只有一张。
    //    改成往上错开，边缘才会露出来；再各转一点点，牌堆的层次一眼可见。
    final offsetY = -i * 20.0;
    final dx = top ? _drag.dx : i * 5.0;
    final dy = top ? _drag.dy : 0.0;
    var rotate = top ? (_drag.dx / 1400).clamp(-0.12, 0.12) : i * 0.03;

    // 抖动：左右各摆三次，幅度随进度衰减。
    var shakeX = 0.0;
    if (_shake.isAnimating) {
      final p = _shake.value;
      shakeX = math.sin(p * math.pi * 6) * 10 * (1 - p);
    }

    // 飞出：朝手势方向滑走并淡出。
    var flyX = 0.0;
    var opacity = 1.0;
    if (top && _flying != null) {
      final f = Curves.easeInCubic.transform(_fly.value);
      flyX = _flyDir * 420 * f;
      opacity = 1 - f;
      rotate = rotate + _flyDir * 0.16 * f;
    }

    final card = _card(widget.tools[i], isDark, top);
    return Transform.translate(
      offset: Offset(dx + flyX + shakeX, dy + offsetY),
      child: Transform.rotate(
        angle: rotate,
        child: Transform.scale(
          scale: scale,
          child: Opacity(opacity: opacity, child: card),
        ),
      ),
    );
  }

  Widget _card(ToolModel tool, bool isDark, bool top) {
    // 拖动方向决定提示色：向左 = 启用（墨黑），向右 = 不启用（警示黄）。
    final enabling = _drag.dx < -24;
    final dropping = _drag.dx > 24;
    final accent = dropping ? const Color(0xFFB45309) : AppTheme.primaryColor;

    final card = Container(
      width: 262,
      height: 300,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        border: Border.all(
          color: dropping
              ? const Color(0xFFB45309).withValues(alpha: 0.35)
              : (isDark ? Colors.white12 : const Color(0xFFEDEDF0)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.16),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: tool.color.withValues(alpha: isDark ? 0.22 : 0.10),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                child: Center(
                  child: ServiceIcon(
                    icon: tool.icon,
                    color: tool.color,
                    logoAsset: tool.logoAsset,
                    size: 30,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                dropping ? S.tr('不启用') : (enabling ? S.tr('启用') : S.tr('新功能')),
                style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  fontWeight: FontWeight.w600,
                  color: accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            tool.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              height: 1.25,
              color: context.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            S.tr(ServiceGroup.titleOf(tool.group)),
            style: TextStyle(
              fontSize: AppTheme.fontCaption,
              color: context.textTertiary,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _descOf(tool),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppTheme.fontSmall,
              height: 1.45,
              color: context.textSecondary,
            ),
          ),
          const Spacer(),
          Row(
            children: [
              Icon(Icons.swipe_rounded, size: 14, color: context.textTertiary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  S.tr('向左滑动启用 · 向右滑动不启用'),
                  style: TextStyle(
                    fontSize: AppTheme.fontCaption,
                    color: context.textTertiary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    if (!top) return IgnorePointer(child: card);

    return GestureDetector(
      onPanUpdate: (d) => setState(() => _drag += d.delta),
      onPanCancel: () => setState(() => _drag = Offset.zero),
      onPanEnd: (_) {
        final dx = _drag.dx;
        if (dx.abs() > 96) {
          _decide(dx < 0);
        } else {
          setState(() => _drag = Offset.zero);
        }
      },
      child: card,
    );
  }

  String _descOf(ToolModel tool) {
    const details = {
      'grade_push': '按学期查成绩，查看每门课的学分和绩点。',
      'exam_query': '查看考试时间、考场和倒计时，也能自己添加或修改考试安排。',
      'empty_classroom': '选好时间和教学楼，看看哪些教室可以自习。',
      'my_study': '对照培养方案，看看已修多少学分、还缺哪些课。',
      'student_evaluation': '给课程排序，生成评价，核对后再提交。',
      'library': '按课程查找资料，下载到手机，或分享自己的文件。',
      'xyl_calendar': '查看教学周和假期，点日期就能添加当天的待办。',
      'textbook': '按学期查看每门课用哪本教材。',
      'campus_map': '搜索教学楼、宿舍和食堂，选择起终点查看校内步行路线。不开定位也能手动选点。',
      'student_handbook': '查阅校规和办事指南，用关键词找到相关条款。',
      'notebook': '记下课堂要点，插入图片，再按课程整理笔记。',
      'chaoxing_sync': '把学习通作业同步到待办，考试同步到考试安排。',
      'cprint_scan': '上传要打印的文件，查看图书馆的打印记录和扫描件。',
      'gomoku': '和电脑或同学下棋，结束后可以逐手复盘。',
      'doudizhu': '和电脑练习出牌，或邀请同学一起玩。',
      'cainiao_pickup': '查看学校菜鸟驿站的待取包裹与取件码，到站亮身份码。',
      'principal_mailbox': '打开无锡学院校长信箱，在线提交建议、咨询与投诉。',
      'timetable_library': '同学的课表可以直接导入，不用一门门加。',
    };
    if (details[tool.id] case final text?) return S.tr(text);
    final hint = ServiceGroup.hintOf(tool.group);
    return hint ?? (tool.needsNetwork ? S.tr('联网后可以用。') : S.tr('不需要联网。'));
  }

  Widget _dots(int total) {
    const at = 0;
    final count = total.clamp(1, 6);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == at ? 16 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: i == at ? 0.92 : 0.34),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        if (total > 6) ...[
          const SizedBox(width: 8),
          Text(
            S.trArgs('共 {n} 个', {'n': total}),
            style: TextStyle(
              fontSize: AppTheme.fontCaption,
              color: Colors.white.withValues(alpha: 0.72),
            ),
          ),
        ],
      ],
    );
  }

  /// 左右两张选择卡。比两个文字按钮更像「做选择」，也不会被当成装饰。
  Widget _choiceCard({
    required String label,
    required String hint,
    required IconData icon,
    required VoidCallback onTap,
    required bool isDark,
    bool strong = false,
  }) {
    final fg = strong
        ? AppTheme.primaryColor
        : (isDark ? Colors.white : AppTheme.textPrimaryLight);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 132,
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
        decoration: BoxDecoration(
          color: strong
              ? Colors.white
              : (isDark ? const Color(0xFF262629) : Colors.white),
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: Border.all(
            color: strong
                ? Colors.transparent
                : (isDark ? Colors.white24 : const Color(0xFFE3E4E8)),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 17, color: fg),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: AppTheme.fontBody,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    hint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppTheme.fontCaption,
                      color: strong
                          ? fg.withValues(alpha: 0.62)
                          : (isDark
                              ? Colors.white.withValues(alpha: 0.5)
                              : AppTheme.textTertiaryLight),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
