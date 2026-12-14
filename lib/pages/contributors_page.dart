import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../services/control_service.dart';
import '../services/ui_prefs.dart';
import '../theme/app_theme.dart';
import '../widgets/style_chrome.dart';

/// 一位贡献者：名字 + 可选备注（如「设计」「测试」）。
class Contributor {
  const Contributor({required this.name, this.note = ''});

  final String name;
  final String note;

  static const defaults = [
    Contributor(name: 'dddouge', note: '主要开发'),
    Contributor(name: '盐泡', note: '项目建议与资金支持'),
    Contributor(name: 'JOKER文', note: '三种 UI 风格方案的开发'),
  ];
}

/// 贡献者名单：像电影片尾一样缓缓上滚。
///
/// 名单优先从控制台读取，拿不到时用内置名单；
/// 只在用户没有关闭动效时自动滚动；拖动可随时接管，松手 3 秒后继续。
class ContributorsPage extends StatefulWidget {
  const ContributorsPage({super.key, this.contributors});

  /// 测试或调用方可以直接给名单，给出时不再联网。
  final List<Contributor>? contributors;

  @override
  State<ContributorsPage> createState() => _ContributorsPageState();
}

class _ContributorsPageState extends State<ContributorsPage>
    with SingleTickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();
  AnimationController? _roll;
  Timer? _resume;
  bool _paused = false;
  List<Contributor> _people = Contributor.defaults;

  @override
  void initState() {
    super.initState();
    final given = widget.contributors;
    if (given != null) {
      _people = given;
      _scheduleRoll();
    } else {
      _load();
    }
  }

  void _scheduleRoll() {
    if (!UiPrefs.motionOff) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startRoll());
    }
  }

  Future<void> _load() async {
    try {
      final items = await ControlService.fetchContributors();
      final people = <Contributor>[
        for (final item in items ?? const [])
          if (item is Map)
            if ((item['name'] as String?)?.trim().isNotEmpty == true)
              Contributor(
                name: (item['name'] as String).trim(),
                note: (item['note'] as String?)?.trim() ?? '',
              ),
      ];
      if (mounted && people.isNotEmpty) setState(() => _people = people);
    } catch (_) {
      // 离线或接口异常：保留内置名单。
    }
    if (mounted) _scheduleRoll();
  }

  void _startRoll() {
    if (!mounted || !_scroll.hasClients) return;
    final max = _scroll.position.maxScrollExtent;
    if (max <= 0) return;
    // 约 26 像素/秒：慢到能读，又不至于让人等太久。
    final seconds = (max / 26).round().clamp(16, 120);
    _roll = AnimationController(
      vsync: this,
      duration: Duration(seconds: seconds),
    )
      ..addListener(_tick)
      // 单向滚到底就停，像真正的片尾字幕；不循环，避免到底后突然跳回开头。
      ..forward();
  }

  void _tick() {
    if (!_scroll.hasClients || _paused) return;
    final max = _scroll.position.maxScrollExtent;
    _scroll.jumpTo(max * _roll!.value);
  }

  bool _onScroll(ScrollNotification n) {
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _resume?.cancel();
      if (!_paused) setState(() => _paused = true);
    } else if (n is ScrollEndNotification && _paused) {
      _resume?.cancel();
      _resume = Timer(const Duration(seconds: 3), () {
        if (!mounted) return;
        // 暂停期间控制器仍在走，恢复前先对齐到用户实际看到的位置，
        // 否则一松手会突然向前跳一大段。
        final max = _scroll.position.maxScrollExtent;
        if (max > 0) {
          _roll!.value = (_scroll.offset / max).clamp(0.0, 1.0);
          _roll!.forward();
        }
        setState(() => _paused = false);
      });
    }
    return false;
  }

  @override
  void dispose() {
    _resume?.cancel();
    _roll?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    return StyledPageScaffold(
      appBar: AppBar(
        title: Text(
          S.tr('贡献者'),
          style: const TextStyle(
              fontSize: AppTheme.fontTitle, fontWeight: FontWeight.w600),
        ),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: ShaderMask(
          // 上下淡出：文字从幕布边缘出现/消失，像片尾字幕。
          shaderCallback: (rect) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
            stops: [0, .10, .86, 1],
          ).createShader(rect),
          blendMode: BlendMode.dstIn,
          child: ListView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 32),
            children: [
              SizedBox(height: h * .52),
              Text(
                '掌上锡院',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w300,
                  letterSpacing: 8,
                  color: context.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              _rule(context),
              const SizedBox(height: 44),
              Text(
                S.tr('贡献者'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.fontCaption,
                  letterSpacing: 6,
                  color: context.textTertiary,
                ),
              ),
              const SizedBox(height: 26),
              for (final person in _people) ...[
                _name(context, person.name),
                if (person.note.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    S.tr(person.note),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: AppTheme.fontCaption,
                      letterSpacing: 2,
                      color: context.textTertiary,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
              ],
              const SizedBox(height: 38),
              _rule(context),
              const SizedBox(height: 26),
              Text(
                S.tr('感谢每一位使用、反馈和陪伴的人'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  height: 1.9,
                  color: context.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '2026',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.fontCaption,
                  letterSpacing: 3,
                  color: context.textTertiary,
                ),
              ),
              SizedBox(height: h * .52),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rule(BuildContext context) => Center(
        child: Container(width: 28, height: 1, color: context.borderColor),
      );

  Widget _name(BuildContext context, String name) => Text(
        name,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: AppTheme.fontDisplay,
          fontWeight: FontWeight.w300,
          letterSpacing: 4,
          color: context.textPrimary,
        ),
      );
}
