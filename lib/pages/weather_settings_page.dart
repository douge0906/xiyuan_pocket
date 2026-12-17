import '../widgets/widget_opacity.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_locale.dart';
import '../services/notification_service.dart';
import '../services/power_status.dart';
import '../services/weather_preferences.dart';
import '../theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/style_chrome.dart';

class WeatherSettingsPage extends StatefulWidget {
  const WeatherSettingsPage({super.key});

  @override
  State<WeatherSettingsPage> createState() => _WeatherSettingsPageState();
}

class _WeatherSettingsPageState extends State<WeatherSettingsPage>
    with WidgetsBindingObserver {
  bool _busy = true;
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _prepare();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) _check();
  }

  Future<void> _prepare() async {
    await WeatherPreferences.load();
    await _check();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _check() async {
    final active =
        WeatherPreferences.on('brief') || WeatherPreferences.on('notifyRain');
    final blocked = active && !await _allowed();
    if (mounted) setState(() => _blocked = blocked);
  }

  Future<bool> _allowed() async {
    try {
      return await WeatherPreferences.channel.invokeMethod<bool>('allowed') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _save(String key, int value) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (value == 1 && (key == 'brief' || key == 'notifyRain')) {
        if (!await _allowed()) {
          await NotificationService.requestPermission(exactAlarms: false);
          if (!await _allowed()) {
            if (mounted) setState(() => _blocked = true);
            return;
          }
        }
      }
      await WeatherPreferences.change(key, value);
      await _check();
    } on PlatformException catch (e) {
      if (e.code == 'blocked' && mounted) {
        setState(() => _blocked = true);
      } else {
        _error();
      }
    } catch (_) {
      _error();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _error() {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(S.tr('天气设置未保存，请重试'))));
  }

  Widget _toggle(String key, String name, {String? why}) {
    return SwitchListTile.adaptive(
      key: ValueKey(key),
      title: Text(S.tr(name),
          style: const TextStyle(
              fontSize: AppTheme.fontBody, fontWeight: FontWeight.w500)),
      subtitle: why == null
          ? null
          : Text(S.tr(why),
              style: TextStyle(
                  fontSize: AppTheme.fontCaption,
                  color: context.textSecondary)),
      value: WeatherPreferences.on(key),
      onChanged: _busy ? null : (v) => _save(key, v ? 1 : 0),
    );
  }

  Widget _choice(String key, List<int> values) {
    return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final v in values)
              ChoiceChip(
                label: Text(key == 'hour'
                    ? '${v.toString().padLeft(2, '0')}:00'
                    : S.trArgs('{n} 分钟', {'n': v})),
                selected: WeatherPreferences.get(key) == v,
                showCheckmark: false,
                onSelected: _busy ? null : (_) => _save(key, v),
              )
          ],
        ));
  }

  Widget _section(String label, List<Widget> children) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
            child: Text(S.tr(label),
                style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    color: context.textSecondary,
                    fontWeight: FontWeight.w600))),
        AppCard(
            radius: AppTheme.radiusLg,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: children)),
      ]);

  @override
  Widget build(BuildContext context) {
    const on = WeatherPreferences.on;
    return PopScope(
        canPop: !_busy,
        child: StyledPageScaffold(
          appBar: AppBar(
              title: Text(S.tr('天气设置')),
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent),
          body: ListView(
              padding: EdgeInsets.fromLTRB(
                  16, 0, 16, MediaQuery.paddingOf(context).bottom + 24),
              children: [
                _section('校园生活提醒', [
                  _toggle('rain', '出门带伞', why: '在首页、天气页和桌面组件显示降水提示'),
                  if (on('rain')) ...[
                    _toggle('course', '结合课表提醒', why: '仅在手机上判断课前这段时间是否有降水'),
                    if (on('course')) _choice('lead', [10, 20, 30, 45]),
                  ],
                  _toggle('clothing', '穿衣与温差'),
                  _toggle('wind', '大风步行提醒'),
                ]),
                _section('天气组件外观', [const WidgetOpacityControl('weather')]),
                _section('手机通知', [
                  _toggle('brief', '每日天气简报', why: '在所选时间起两小时内发送一次，错过不补发'),
                  if (on('brief')) _choice('hour', [7, 8, 9, 10]),
                  _toggle('notifyRain', '降水提醒',
                      why: '未来一小时可能有明显降水时提醒，四小时内最多一次'),
                  if (_blocked)
                    Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 8),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(S.tr('系统通知未开启，请允许掌上锡院和校园天气通知。')),
                              TextButton(
                                  onPressed:
                                      PowerStatus.openNotificationSettings,
                                  child: Text(S.tr('打开系统通知设置'))),
                            ])),
                ]),
                Padding(
                    padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                    child: Text(
                        S.tr(
                            '通知独立于页面提示。按北京时间 22:00 至次日 07:00 静默。省电模式或网络异常可能使通知延迟或跳过。'),
                        style: TextStyle(
                            fontSize: AppTheme.fontCaption,
                            height: 1.6,
                            color: context.textSecondary))),
              ]),
        ));
  }
}
