import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class GameFeedback extends StatefulWidget {
  const GameFeedback(this.game, {super.key});
  final String game;
  static final _options = <String, bool>{};
  static bool motion(String game) => _options['${game}_animation'] ?? true;
  static Future<void> load(String game) async {
    final p = await SharedPreferences.getInstance();
    for (final k in ['sound', 'animation', 'haptic']) {
      final key = '${game}_$k';
      _options[key] = p.getBool(key) ?? k == 'animation';
    }
  }

  static void play(String game) {
    if (_options['${game}_sound'] == true) {
      SystemSound.play(SystemSoundType.click);
    }
    if (_options['${game}_haptic'] == true) HapticFeedback.selectionClick();
  }

  @override
  State<GameFeedback> createState() => _GameFeedback();
}

class _GameFeedback extends State<GameFeedback> {
  @override
  void initState() {
    super.initState();
    GameFeedback.load(widget.game);
  }

  @override
  Widget build(BuildContext context) => IconButton(
      tooltip: '游戏反馈',
      icon: const Icon(Icons.tune),
      onPressed: () async {
        await GameFeedback.load(widget.game);
        if (!context.mounted) return;
        await showDialog<void>(
            context: context,
            builder: (ctx) => StatefulBuilder(
                builder: (c, refresh) => AlertDialog(
                    title: const Row(children: [
                      Expanded(child: Text('游戏反馈')),
                      CloseButton()
                    ]),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      for (final (k, label) in [
                        ('sound', '系统音效'),
                        ('haptic', '振动'),
                        ('animation', '动画')
                      ])
                        SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(label),
                            value: GameFeedback._options['${widget.game}_$k']!,
                            onChanged: (v) async {
                              final key = '${widget.game}_$k';
                              refresh(() => GameFeedback._options[key] = v);
                              await (await SharedPreferences.getInstance())
                                  .setBool(key, v);
                            })
                    ]))));
      });
}
