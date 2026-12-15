import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import '../services/widget_sync_service.dart';

class WidgetOptions extends StatefulWidget {
  const WidgetOptions({super.key});
  @override
  State<WidgetOptions> createState() => _WidgetOptions();
}

class _WidgetOptions extends State<WidgetOptions> {
  bool hidden = false, loaded = false, busy = false;
  String target = 'default';
  double opacity = 100;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    hidden = await HomeWidget.getWidgetData<bool>('pocket_private') ?? false;
    target =
        await HomeWidget.getWidgetData<String>('pocket_target') ?? 'default';
    opacity = (await HomeWidget.getWidgetData<int>('pocket_opacity') ?? 100)
        .toDouble();
    if (mounted) setState(() => loaded = true);
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      await HomeWidget.saveWidgetData<bool>('pocket_private', hidden);
      await HomeWidget.saveWidgetData<int>('pocket_opacity', opacity.round());
      await HomeWidget.saveWidgetData<String>('pocket_target', target);
      await WidgetSyncService.syncTodayCourses();
      await WidgetSyncService.renderNow();
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('未能更新桌面组件，请重试')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('组件隐私与背景')),
      body: SafeArea(
          child: !loaded
              ? const Center(child: CircularProgressIndicator())
              : AbsorbPointer(
                  absorbing: busy,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    const Text('适用于桌面课表、考试、一卡通和倒数日。天气组件保持原样。'),
                    SwitchListTile(
                        title: const Text('隐藏个人信息'),
                        subtitle: const Text('桌面只显示应用名称，点击仍会打开应用。'),
                        value: hidden,
                        onChanged: (v) => setState(() => hidden = v)),
                    Text('背景不透明度 · ${opacity.round()}%'),
                    Slider(
                        value: opacity,
                        min: 20,
                        max: 100,
                        divisions: 16,
                        onChanged: (v) => setState(() => opacity = v)),
                    DropdownButtonFormField<String>(
                        value: target,
                        decoration: const InputDecoration(labelText: '点击组件时打开'),
                        items: [
                          for (final e in const {
                            'default': '各自详情',
                            'course': '课表',
                            'exam': '考试',
                            'weather': '天气',
                            'card': '一卡通'
                          }.entries)
                            DropdownMenuItem(value: e.key, child: Text(e.value))
                        ],
                        onChanged: (v) => setState(() => target = v!)),
                    const SizedBox(height: 18),
                    FilledButton(
                        onPressed: save, child: Text(busy ? '更新中…' : '应用到桌面'))
                  ]))));
}
