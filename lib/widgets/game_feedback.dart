import '../theme/app_theme.dart';
import 'dart:async';
import 'action_panel.dart';
import '../services/game_sound.dart'
    if (dart.library.js_interop) '../services/game_sound_web.dart' as sound;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class GameFeedback extends StatefulWidget {
  const GameFeedback(this.game,
      {super.key, this.inMatch = false, this.changed});
  final bool inMatch;
  final VoidCallback? changed;
  static final _levels = <String, double>{};
  static _GameFeedback? _active;
  static bool _foreground = true;
  static bool _enabled(String game, String option) =>
      _options['${game}_$option'] == true;
  static Future<bool> _music(String game) async {
    final active = _active;
    if (active == null || active.widget.game != game) return true;
    if (!_foreground || !_enabled(game, 'music')) {
      if (active._started) {
        active._started = false;
        await sound.stopMusic();
      }
      return true;
    }
    active._started = true;
    return sound.clip(game, _levels[game] ?? .35, loop: true);
  }

  final String game;
  static final _options = <String, bool>{};
  static bool motion(String game) => _options['${game}_animation'] ?? true;
  static Future<void> load(String game) async {
    final p = await SharedPreferences.getInstance();
    _levels[game] = (p.getDouble('${game}_volume') ?? .35).clamp(.05, 1.0);
    for (final k in ['sound', 'animation', 'haptic', 'music']) {
      final key = '${game}_$k';
      _options[key] = p.getBool(key) ?? k == 'animation';
    }
  }

  static void prepare(String game) {
    if (_enabled(game, 'sound') || _enabled(game, 'music')) sound.unlock();
  }

  static void cue(String game, String event, {bool touch = false}) {
    if (!_foreground) return;
    if (_enabled(game, 'sound')) unawaited(sound.clip(event, .72));
    if (touch && _enabled(game, 'haptic')) {
      unawaited(HapticFeedback.mediumImpact());
    }
  }

  static void play(String game) {
    if (!_foreground) return;
    if (_options['${game}_sound'] == true) {
      unawaited(sound.play(game));
    }
    if (_options['${game}_haptic'] == true) {
      unawaited(HapticFeedback.mediumImpact());
    }
  }

  static Future<void> open(BuildContext context, String game) async {
    await load(game);
    if (!context.mounted) return;
    await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (c, refresh) {
              Future<void> listen() async {
                sound.unlock();
                final ok = await sound.play(game);
                if (!ok && c.mounted) {
                  ScaffoldMessenger.of(c).showSnackBar(
                      const SnackBar(content: Text('未能播放，请检查媒体音量或浏览器声音权限')));
                }
              }

              return ActionPanel(
                  title: game == 'ddz' ? '斗地主 · 游戏反馈' : '五子棋 · 游戏反馈',
                  caption: '音效跟随媒体音量，可在这里试听',
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    for (final (k, label, icon) in [
                      ('sound', '游戏音效', Icons.volume_up_outlined),
                      ('haptic', '振动', Icons.vibration_rounded),
                      ('animation', '动画', Icons.animation_rounded)
                    ])
                      SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          secondary: Icon(icon),
                          title: Text(label),
                          value: GameFeedback._options['${game}_$k']!,
                          onChanged: (v) async {
                            final key = '${game}_$k';
                            refresh(() => GameFeedback._options[key] = v);
                            if (v && k == 'sound') unawaited(listen());
                            if (v && k == 'haptic') {
                              unawaited(HapticFeedback.mediumImpact());
                            }
                            await (await SharedPreferences.getInstance())
                                .setBool(key, v);
                          }),
                    Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                            onPressed: listen,
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('试听音效'))),
                    Divider(color: c.borderColor),
                    SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        secondary: const Icon(Icons.music_note_outlined),
                        title: const Text('对局背景音乐'),
                        subtitle: Text(_active?.widget.game == game
                            ? '离开对局自动停止'
                            : '进入对局时播放'),
                        value: _enabled(game, 'music'),
                        onChanged: (v) async {
                          sound.unlock();
                          refresh(() => _options['${game}_music'] = v);
                          final ok = await _music(game);
                          if (!ok && c.mounted) {
                            ScaffoldMessenger.of(c).showSnackBar(
                                const SnackBar(content: Text('播放失败，请检查媒体权限')));
                          }
                          await (await SharedPreferences.getInstance())
                              .setBool('${game}_music', v);
                        }),
                    if (_enabled(game, 'music'))
                      Row(children: [
                        const Icon(Icons.volume_down_outlined),
                        Expanded(
                            child: Slider(
                                min: .05,
                                max: 1,
                                divisions: 19,
                                value: _levels[game]!,
                                onChanged: (v) =>
                                    refresh(() => _levels[game] = v),
                                onChangeEnd: (v) async {
                                  await _music(game);
                                  await (await SharedPreferences.getInstance())
                                      .setDouble('${game}_volume', v);
                                })),
                        Text('${(_levels[game]! * 100).round()}%')
                      ]),
                    OutlinedButton.icon(
                        onPressed: () =>
                            sound.clip(game == 'ddz' ? 'deal' : 'win', .72),
                        icon: const Icon(Icons.graphic_eq),
                        label: Text(game == 'ddz' ? '试听发牌' : '试听获胜')),
                  ]));
            }));
  }

  @override
  State<GameFeedback> createState() => _GameFeedback();
}

class _GameFeedback extends State<GameFeedback> with WidgetsBindingObserver {
  bool _activeRoute = false;
  bool _started = false;
  int _request = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    GameFeedback._foreground = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (!widget.inMatch) GameFeedback.load(widget.game);
  }

  @override
  void didUpdateWidget(GameFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.game == widget.game && oldWidget.inMatch == widget.inMatch) {
      return;
    }
    _stop();
    _activeRoute = false;
    if (!widget.inMatch) GameFeedback.load(widget.game);
    _updateRoute();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateRoute();
  }

  void _updateRoute() {
    final visible = widget.inMatch && TickerMode.of(context);
    if (visible == _activeRoute) return;
    _activeRoute = visible;
    if (visible) {
      GameFeedback._active = this;
      final req = ++_request;
      GameFeedback.load(widget.game).then((_) {
        if (mounted && _request == req && _activeRoute) {
          GameFeedback._music(widget.game);
        }
      });
    } else {
      _stop();
    }
  }

  void _stop() {
    _request++;
    if (GameFeedback._active == this) {
      GameFeedback._active = null;
      if (_started) {
        _started = false;
        unawaited(sound.stopMusic());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    GameFeedback._foreground = state == AppLifecycleState.resumed;
    if (GameFeedback._active == this &&
        GameFeedback._enabled(widget.game, 'music')) {
      unawaited(GameFeedback._music(widget.game));
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
      tooltip: '游戏反馈',
      icon: const Icon(Icons.tune),
      onPressed: () async {
        GameFeedback.prepare(widget.game);
        await GameFeedback.open(context, widget.game);
        if (mounted) widget.changed?.call();
      });
}
