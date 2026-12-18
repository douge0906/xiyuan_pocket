import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';

import '../../services/app_locale.dart';
import '../../services/campus_location.dart';

Widget buildCampus3DWebView({
  required ValueChanged<bool> onLoaded,
  String? initialBuilding,
}) =>
    _NavigationView(initialBuilding, onLoaded);

class _NavigationView extends StatefulWidget {
  const _NavigationView(this.target, this.onLoaded);
  final String? target;
  final ValueChanged<bool> onLoaded;

  @override
  State<_NavigationView> createState() => _NavigationViewState();
}

class _NavigationViewState extends State<_NavigationView>
    with WidgetsBindingObserver {
  MethodChannel? _channel;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  Future<void> _connect(int id) async {
    if (!mounted) return;
    final channel = MethodChannel('wxxy/campus_navigation/$id');
    _channel = channel;
    channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      switch (call.method) {
        case 'ready':
          widget.onLoaded(true);
        case 'failed':
          widget.onLoaded(false);
        case 'permission':
          final approximate = call.arguments == 'approximate';
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text(S.tr(approximate ? '校园导航需要精确位置，也可手动选点' : '定位权限已关闭，可手动选点')),
            action: SnackBarAction(
                label: S.tr('去设置'),
                onPressed: () {
                  if (mounted) CampusLocation.settings('blocked');
                }),
          ));
      }
    });
    await _invoke('start');
  }

  Future<void> _invoke(String method) async {
    try {
      await _channel?.invokeMethod<void>(method);
    } on PlatformException {
      if (mounted && method == 'start') widget.onLoaded(false);
    } on MissingPluginException {
      if (mounted && method == 'start') widget.onLoaded(false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) unawaited(_invoke('pause'));
    if (state == AppLifecycleState.resumed) unawaited(_invoke('resume'));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 地图占据整个内容区，无需 Flutter 对每帧 WebGL 画面再做纹理变换。
    const kind = 'wxxy/campus_navigation';
    return PlatformViewLink(
      viewType: kind,
      surfaceFactory: (context, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        hitTestBehavior: PlatformViewHitTestBehavior.opaque,
        gestureRecognizers: {
          Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
        },
      ),
      onCreatePlatformView: (params) {
        final view = PlatformViewsService.initExpensiveAndroidView(
          id: params.id,
          viewType: kind,
          layoutDirection: Directionality.of(context),
          creationParams: widget.target,
          creationParamsCodec: const StandardMessageCodec(),
          onFocus: () => params.onFocusChanged(true),
        );
        view.addOnPlatformViewCreatedListener(params.onPlatformViewCreated);
        view.addOnPlatformViewCreatedListener(_connect);
        unawaited(view.create().onError((_, __) {
          if (mounted) widget.onLoaded(false);
        }));
        return view;
      },
    );
  }
}
