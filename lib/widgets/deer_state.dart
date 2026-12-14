import 'package:flutter/material.dart';

enum DeerMood { complete, offline, exam }

/// 复用锡小鹿原画。仅在空状态与主动查看的完成反馈中出现。
class DeerState extends StatelessWidget {
  const DeerState(this.mood, {super.key, required this.size});
  final DeerMood mood;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final icon = switch (mood) {
      DeerMood.complete => Icons.check_rounded,
      DeerMood.offline => Icons.wifi_off_rounded,
      DeerMood.exam => Icons.menu_book_rounded,
    };
    return ExcludeSemantics(
      child: SizedBox.square(
          dimension: size,
          child: Stack(
            children: [
              Positioned.fill(
                  right: size * .1,
                  bottom: size * .1,
                  child: Transform.rotate(
                      angle: mood == DeerMood.offline ? -.10 : .0,
                      child: ClipRRect(
                          borderRadius: BorderRadius.circular(size * .30),
                          child: Image.asset('assets/images/app_icon.png',
                              width: size, height: size, fit: BoxFit.cover)))),
              Positioned(
                  bottom: 1,
                  right: 1,
                  child: DecoratedBox(
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.primaryContainer,
                          border: Border.all(color: colors.surface, width: 2)),
                      child: Padding(
                          padding: EdgeInsets.all(size * .07),
                          child: Icon(icon,
                              size: size * .26,
                              color: colors.onPrimaryContainer)))),
            ],
          )),
    );
  }
}
