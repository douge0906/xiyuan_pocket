import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/app_locale.dart';
import '../../theme/app_theme.dart';
// 3D 地图的双端实现：
//   安卓 / iOS → WebView 加载 assets 里的单文件 HTML（campus3d_view_io.dart）
//   Web       → iframe + HtmlElementView（campus3d_view_web.dart）
//   其它      → 占位提示（campus3d_view_stub.dart）
// 条件导入按 dart.library.js_util 区分 Web（与 Flutter 自身 HtmlElementView 一致），
// 按 dart.library.io 区分移动端。
import 'campus3d_view_stub.dart'
    if (dart.library.js_util) 'campus3d_view_web.dart'
    if (dart.library.io) 'campus3d_view_io.dart';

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
        RegExp(r'^(.+?)楼?[-－]?(\d{3,4})(?:教室|室)?$').firstMatch(compact);
    if (match == null || '${match[1]}楼' != name) return name;
    return '$name${match[2]}';
  }

  @override
  State<CampusMapPage> createState() => _CampusMapPageState();
}

class _CampusMapPageState extends State<CampusMapPage> {
  /// 3D 地图资源。WebView 的 loadFlutterAsset 与 Web 的 iframe 用的是同一个
  /// 相对路径（就是 pubspec.yaml 里 assets 段写的那个）。
  static const String _map3dAsset = 'assets/map/campus3d.html';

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
    // 进入页面即锁定为默认竖屏，并显示系统栏。
    _applyOrientation();
  }

  @override
  void dispose() {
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
    return Scaffold(
      backgroundColor: context.scaffoldColor,
      appBar: AppBar(
        title: Text(S.tr('校园地图'),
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
      body: buildCampus3DWebView(
        assetKey: _map3dAsset,
        initialBuilding: widget.initialBuilding,
      ),
    );
  }
}
