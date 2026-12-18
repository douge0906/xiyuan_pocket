import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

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
    Contributor(name: 'ALLIN_Jing', note: '3d校园地图精细化升级'),
  ];
}

/// 贡献者名单：像电影片尾一样缓缓上滚。
///
/// 名单优先从控制台读取，拿不到时用内置名单；
/// 只在用户没有关闭动效时自动滚动；拖动可随时接管，松手 3 秒后继续。
class ContributorsPage extends StatefulWidget {
  const ContributorsPage({super.key, this.contributors}) : footer = null;

  /// 两种名单共用片尾样式，赞助者没有内置名单，也不使用贡献者的缓存。
  const ContributorsPage.sponsors({super.key, required Widget supportButton})
      : footer = supportButton,
        contributors = null;

  final Widget? footer;
  bool get sponsors => footer != null;

  /// 测试或调用方可以直接给名单，给出时不再联网。
  final List<Contributor>? contributors;

  @override
  State<ContributorsPage> createState() => _ContributorsPageState();
}

class _ContributorsPageState extends State<ContributorsPage>
    with SingleTickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();
  late final Ticker _roll;
  Duration _lastFrame = Duration.zero;
  Timer? _resume;
  bool _paused = false;
  List<Contributor> _people = const [];
  bool _loading = false;
  bool _failed = false;

  String get _title => widget.sponsors ? S.tr('赞助与致谢') : S.tr('贡献者');

  @override
  void initState() {
    super.initState();
    _roll = createTicker(_tick);
    final given = widget.contributors;
    if (given != null) {
      _people = given;
    } else {
      if (widget.sponsors) {
        _loading = true;
      } else {
        _people = Contributor.defaults;
      }
      _load();
    }
  }

  bool get _reduceMotion =>
      UiPrefs.motionOff ||
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.accessibleNavigationOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reduceMotion) {
      _roll.stop();
    } else {
      _scheduleRoll();
    }
  }

  void _scheduleRoll() {
    if (!UiPrefs.motionOff) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startRoll());
    }
  }

  Future<void> _load() async {
    List<dynamic>? items;
    try {
      items = widget.sponsors
          ? await ControlService.fetchSponsors()
          : await ControlService.fetchContributors();
    } catch (_) {
      // 贡献者离线时保留内置名单，赞助者仅展示服务器明确公开的昵称。
    }
    if (!mounted) return;
    final people = <Contributor>[];
    for (final item in items ?? const []) {
      if (item is! Map) continue;
      final name = item['name'], note = item['note'];
      if (name is! String || name.trim().isEmpty) continue;
      people.add(Contributor(
        name: name.trim(),
        note: note is String ? note.trim() : '',
      ));
    }
    setState(() {
      _loading = false;
      _failed = items == null;
      if (widget.sponsors || people.isNotEmpty) _people = people;
    });
    _scheduleRoll();
  }

  void _startRoll() {
    if (!mounted ||
        !_scroll.hasClients ||
        _paused ||
        _roll.isActive ||
        _reduceMotion) {
      return;
    }
    if (_scroll.position.extentAfter <= 0) return;
    _lastFrame = Duration.zero;
    _roll.start();
  }

  // 名单异步返回时滚动范围会变化。按实际位移滚动，避免按百分比跳过新名字。
  void _tick(Duration elapsed) {
    final delta = elapsed - _lastFrame;
    _lastFrame = elapsed;
    if (!_scroll.hasClients ||
        delta <= Duration.zero ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    final position = _scroll.position;
    final step = delta.inMicroseconds.clamp(0, 100000) * 26 / 1000000;
    if (position.extentAfter <= step) {
      _roll.stop();
      if (position.extentAfter > 0) _scroll.jumpTo(position.maxScrollExtent);
      return;
    }
    _scroll.jumpTo(position.pixels + step);
  }

  bool _onScroll(ScrollNotification n) {
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _resume?.cancel();
      _roll.stop();
      _paused = true;
    } else if (n is ScrollEndNotification && _paused) {
      _resume?.cancel();
      _resume = Timer(const Duration(seconds: 3), () {
        _paused = false;
        _startRoll();
      });
    }
    return false;
  }

  @override
  void dispose() {
    _resume?.cancel();
    _roll.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    final compact = widget.sponsors && _reduceMotion;
    final appBar = AppBar(
      title: Text(
        _title,
        style: const TextStyle(
            fontSize: AppTheme.fontTitle, fontWeight: FontWeight.w600),
      ),
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
    );
    return StyledPageScaffold(
      appBar: appBar,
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
              SizedBox(
                  height:
                      compact ? h * .13 : h * (widget.sponsors ? .36 : .52)),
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
                widget.sponsors ? S.tr('赞助者') : S.tr('贡献者'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.fontCaption,
                  letterSpacing: 6,
                  color: context.textTertiary,
                ),
              ),
              const SizedBox(height: 26),
              if (widget.sponsors && _people.isEmpty) _sponsorStatus(context),
              for (final person in _people) ...[
                _name(context, person.name),
                if (person.note.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    widget.sponsors ? person.note : S.tr(person.note),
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
                widget.sponsors
                    ? S.tr('感谢每一位支持掌上锡院的同学')
                    : S.tr('感谢每一位使用、反馈和陪伴的人'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  height: 1.9,
                  color: context.textSecondary,
                ),
              ),
              if (widget.sponsors) ...[
                const SizedBox(height: 26),
                Center(child: widget.footer),
              ] else ...[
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
              ],
              SizedBox(
                  height:
                      compact ? h * .15 : h * (widget.sponsors ? .34 : .52)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sponsorStatus(BuildContext context) {
    return Column(children: [
      Text(
        _loading
            ? S.tr('加载中…')
            : _failed
                ? S.tr('暂时无法读取赞助者名单')
                : S.tr('暂无公开署名'),
        textAlign: TextAlign.center,
        style: TextStyle(
            color: context.textSecondary, fontSize: AppTheme.fontBody),
      ),
      if (_failed && !_loading)
        TextButton(
          onPressed: () {
            setState(() => _loading = true);
            _load();
          },
          child: Text(S.tr('重试')),
        ),
    ]);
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
