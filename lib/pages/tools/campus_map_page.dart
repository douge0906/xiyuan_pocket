import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/app_locale.dart';
import '../../theme/app_theme.dart';
import 'campus_assets.dart';
import 'campus_map_loading.dart';
// 3D 地图实现：WebView 加载 assets 里的单文件 HTML（campus3d_view_io.dart）。
// webview_flutter 只有 android / ios 实现，本项目只发安卓，因此不再保留
// Web 端 iframe 方案与占位实现（条件导入已取消）。
import 'campus3d_view_io.dart';

class CampusMapPage extends StatefulWidget {
  const CampusMapPage({super.key, this.initialBuilding});

  final String? initialBuilding;

  static final _teaching = RegExp(
    r'(勤学|笃学|敏学|思源|思泉|思贤|思齐|尚美|尚诚|尚真|尚善)(?:楼|(?=[-－]?\d))',
  );

  static String? teachingBuilding(String room) {
    final names = _teaching
        .allMatches(room.replaceAll(RegExp(r'\s+'), ''))
        .map((match) => '${match[1]}楼')
        .toSet();
    return names.length == 1 ? names.single : null;
  }

  /// 只传正规化后的楼名和教室号。多地点、楼层描述或座位号不参与猜测。
  static String? classroomTarget(String room) {
    final name = teachingBuilding(room);
    if (name == null) return null;
    final compact = room.replaceAll(RegExp(r'\s+'), '');
    final match =
        RegExp(r'^(?:[A-Za-z]\d{1,2}[-－]?)?(.+?)楼?[-－]?(\d{3,4})(?:教室|室)?$')
            .firstMatch(compact);
    if (match == null || '${match[1]}楼' != name) return name;
    return '$name${match[2]}';
  }

  @override
  State<CampusMapPage> createState() => _CampusMapPageState();
}

class _CampusMapPageState extends State<CampusMapPage> {
  int _session = 0;
  bool _loading = true;
  bool _failed = false;
  bool _slow = false;
  Timer? _timer;

  void _start() {
    _timer?.cancel();
    final session = ++_session;
    _loading = true;
    _failed = false;
    _slow = false;
    // 低性能设备首次初始化 WebGL 可能较慢，保留正在加载的实例及其就绪回调。
    _timer = Timer(const Duration(seconds: 12), () {
      if (mounted && session == _session && _loading) {
        setState(() => _slow = true);
      }
    });
  }

  void _finish(int session, bool success) {
    if (!mounted || session != _session || _failed || (!_loading && success)) {
      return;
    }
    _timer?.cancel();
    setState(() {
      _loading = false;
      _failed = !success;
    });
  }

  static const List<DeviceOrientation> _portrait = [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ];
  static const List<DeviceOrientation> _landscapeOrientations = [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ];

  /// 默认竖屏（false）；true 为横屏。
  bool _landscape = false;

  @override
  void initState() {
    super.initState();
    _start();
    // 进入页面即锁定为默认竖屏，并显示系统栏。
    _applyOrientation();
  }

  @override
  void dispose() {
    _timer?.cancel();
    // 离开页面务必还原竖屏与系统栏，否则会影响其它页面。
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(_portrait);
    super.dispose();
  }

  void _applyOrientation() {
    if (_landscape) {
      SystemChrome.setPreferredOrientations(_landscapeOrientations);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setPreferredOrientations(_portrait);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  void _toggleOrientation() {
    setState(() => _landscape = !_landscape);
    _applyOrientation();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final target = widget.initialBuilding;
    return Scaffold(
      backgroundColor: context.scaffoldColor,
      appBar: AppBar(
        title: Text(target == null ? S.tr('校园地图') : "${S.tr('校园地图')} · $target",
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: context.cardColor,
        actions: [
          IconButton(
            onPressed: _toggleOrientation,
            tooltip: S.tr('切换方向'),
            icon: Icon(_landscape
                ? Icons.stay_current_portrait_rounded
                : Icons.stay_current_landscape_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _failed
            ? CampusMapFailure(retry: () => setState(_start))
            : Stack(
                fit: StackFit.expand,
                children: [
                  KeyedSubtree(
                    key: ValueKey(session),
                    child: buildCampus3DWebView(
                      initialBuilding: target,
                      onLoaded: (ready) => _finish(session, ready),
                    ),
                  ),
                  if (_loading)
                    CampusMapLoading(
                        slow: _slow, retry: () => setState(_start)),
                ],
              ),
      ),
    );
  }
}
