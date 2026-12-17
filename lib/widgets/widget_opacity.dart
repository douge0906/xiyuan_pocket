import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';

import '../services/widget_sync_service.dart';
import '../theme/app_theme.dart';

/// 直接使用桌面进程也能读取的偏好，旧全局值只作为未调整组件的默认值。
class WidgetOpacity {
  static String key(String kind) => 'pocket_opacity_$kind';

  static Future<int> read(String kind) async {
    try {
      final local = await HomeWidget.getWidgetData<int>(key(kind));
      final fallback = local != null || kind == 'weather'
          ? null
          : await HomeWidget.getWidgetData<int>('pocket_opacity');
      return (local ?? fallback ?? 100).clamp(0, 100);
    } on MissingPluginException {
      return 100;
    } on PlatformException {
      return 100;
    }
  }

  static Future<void> save(String kind, int value) async {
    final ok =
        await HomeWidget.saveWidgetData<int>(key(kind), value.clamp(0, 100));
    if (ok != true) throw StateError('组件设置保存失败');
    if (kind == 'weather') {
      await const MethodChannel('wxxy/widget_status')
          .invokeMethod<bool>('renderWeather');
    } else {
      await WidgetSyncService.renderNow();
    }
  }
}

class WidgetOpacityControl extends StatefulWidget {
  const WidgetOpacityControl(this.kind, {super.key, this.onPreview});
  final String kind;
  final ValueChanged<int>? onPreview;
  @override
  State<WidgetOpacityControl> createState() => _WidgetOpacityControlState();
}

class _WidgetOpacityControlState extends State<WidgetOpacityControl> {
  int? percent;
  bool saving = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final value = await WidgetOpacity.read(widget.kind);
    if (mounted) setState(() => percent = value);
  }

  void _preview(double value) {
    setState(() => percent = value.round());
    widget.onPreview?.call(value.round());
  }

  Future<void> _commit(double value) async {
    setState(() => saving = true);
    try {
      await WidgetOpacity.save(widget.kind, value.round());
    } catch (_) {
      await _load();
      if (!mounted) return;
      widget.onPreview?.call(percent ?? 100);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('未能更新桌面组件，请重试')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(children: [
          Row(children: [
            Expanded(
                child: Text('背景不透明度',
                    style: TextStyle(
                        color: context.textPrimary,
                        fontSize: AppTheme.fontBody))),
            Text(percent == null ? '—' : '$percent%',
                style: TextStyle(
                    color: context.textSecondary,
                    fontSize: AppTheme.fontSmall)),
          ]),
          Slider(
            value: (percent ?? 100).toDouble(),
            max: 100,
            divisions: 20,
            semanticFormatterCallback: (v) => '${v.round()}%',
            onChanged: percent == null || saving ? null : _preview,
            onChangeEnd: _commit,
          ),
        ]),
      );
}
