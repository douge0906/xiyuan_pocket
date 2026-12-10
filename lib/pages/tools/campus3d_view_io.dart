// 安卓 / iOS 端 3D 地图：用 WebView 加载打包进 assets 的单文件 HTML。
//
// `webview_flutter` 只有 android / ios 实现；本项目只发安卓，直接静态引用。
//
// HTML 本身完全自包含（无外链、无模块 import、无 fetch），
// 离线可跑、不联网、不申请定位权限。

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

Widget buildCampus3DWebView({required String assetKey, String? initialBuilding}) {
  return _Campus3DWebView(assetKey: assetKey, initialBuilding: initialBuilding);
}

class _Campus3DWebView extends StatefulWidget {
  const _Campus3DWebView({required this.assetKey, this.initialBuilding});

  final String? initialBuilding;

  final String assetKey;

  @override
  State<_Campus3DWebView> createState() => _Campus3DWebViewState();
}

class _Campus3DWebViewState extends State<_Campus3DWebView> {
  late final WebViewController _controller;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFEDECEA));
    // loadFlutterAsset 会落到 file:///android_asset/<key>，并自动开启
    // setAllowFileAccess（见 webview_flutter_android 的 loadFlutterAsset 实现）。
    _load();
  }

  Future<void> _load() async {
    final name = widget.initialBuilding;
    if (name != null) {
      await _controller.setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) async {
          if (!mounted) return;
          await _controller.runJavaScript('focusBuilding(${jsonEncode(name)})');
        },
      ));
    }
    if (mounted) await _controller.loadFlutterAsset(widget.assetKey);
  }

  @override
  Widget build(BuildContext context) {
    return WebViewWidget(controller: _controller);
  }
}
